import Foundation
import Virtualization
import vmnet

enum Network {
    // Swift imports vmnet's CF_RETURNS_RETAINED handles as OpaquePointer,
    // so ARC doesn't balance the create calls for us.
    private static func release(_ handle: OpaquePointer) {
        Unmanaged<AnyObject>.fromOpaque(UnsafeRawPointer(handle)).release()
    }

    struct ReservationFailure: LocalizedError {
        let subnet: String
        let code: UInt32
        var errorDescription: String? {
            "Cannot reserve \(subnet).0/24 (\(code)). Check vmnet signing and subnet conflicts."
        }
    }

    // A tunnel can route a different network from its own interface address.
    // Read the numeric destination column, including abbreviated IPv4 CIDRs.
    static func routes() throws -> [String] {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/netstat")
        task.arguments = ["-rn", "-f", "inet"]
        let pipe = Pipe()
        task.standardOutput = pipe
        try task.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw Failure("Cannot read IPv4 routes.") }
        return String(decoding: data, as: UTF8.self).split(separator: "\n").compactMap {
            $0.split(whereSeparator: { $0.isWhitespace }).first.map(String.init)
        }
    }

    struct Route {
        let base: UInt32
        let mask: UInt32

        init?(_ destination: String) {
            let parts = destination.split(separator: "/")
            guard let first = parts.first else { return nil }
            let octets = first.split(separator: ".")
            guard (1...4).contains(octets.count) else { return nil }
            var address: UInt32 = 0
            for (index, value) in octets.enumerated() {
                guard let byte = UInt8(value) else { return nil }
                address |= UInt32(byte) << (24 - 8 * index)
            }
            let length = parts.count == 2 ? Int(parts[1]) ?? 0 : octets.count * 8
            // Full-tunnel VPNs can express the default as two /1 routes.
            guard (2...32).contains(length) else { return nil }
            mask = UInt32.max << (32 - min(length, 24))
            base = address & mask
        }

        func intersects(_ prefix: String) -> Bool {
            var ip = in_addr()
            guard inet_pton(AF_INET, prefix + ".0", &ip) == 1 else { return true }
            return UInt32(bigEndian: ip.s_addr) & mask == base
        }
    }

    static func allocate(excluding taken: Set<String>, destinations: [String]? = nil) throws -> String {
        let used = try (destinations ?? routes()).compactMap(Route.init)
        for pool in ["192.168", "172.30", "10.231"] {
            for index in 64...254 {
                let candidate = "\(pool).\(index)"
                if !taken.contains(candidate) && !used.contains(where: { $0.intersects(candidate) }) {
                    return candidate
                }
            }
        }
        throw Failure("No free guest subnet in the configured address pools.")
    }

    // Reservations can exist before a route appears. Only new machines may
    // change address. Bound attempts because vmnet reports a generic failure.
    static func reserve<T>(_ machine: inout Machine, excluding taken: Set<String>,
                           destinations: [String], make: (Machine) throws -> T) throws -> T {
        var excluded = taken
        for _ in 0..<7 {
            do {
                return try make(machine)
            } catch let error as ReservationFailure where error.code == vmnet_return_t.VMNET_FAILURE.rawValue {
                excluded.insert(machine.subnet)
                machine.subnet = try allocate(excluding: excluded, destinations: destinations)
            }
        }
        return try make(machine)
    }

    static func device(for machine: Machine) throws -> VZVirtioNetworkDeviceConfiguration {
        func check(_ result: vmnet_return_t) throws {
            guard result == .VMNET_SUCCESS else {
                throw Failure("vmnet failed (\(result.rawValue)) on \(machine.subnet).0/24.")
            }
        }
        var result = vmnet_return_t.VMNET_SUCCESS
        guard let config = vmnet_network_configuration_create(.VMNET_SHARED_MODE, &result) else {
            throw Failure("Cannot configure vmnet (\(result.rawValue)). Check com.apple.developer.networking.vmnet.")
        }
        defer { release(config) }
        var gateway = in_addr(), mask = in_addr(), guest = in_addr()
        guard inet_pton(AF_INET, machine.subnet + ".1", &gateway) == 1,
              inet_pton(AF_INET, "255.255.255.0", &mask) == 1,
              inet_pton(AF_INET, machine.ip, &guest) == 1,
              let mac = VZMACAddress(string: machine.mac) else { throw Failure("Invalid network configuration.") }
        try check(vmnet_network_configuration_set_ipv4_subnet(config, &gateway, &mask))
        var hardware = mac.ethernetAddress
        try check(vmnet_network_configuration_add_dhcp_reservation(config, &hardware, &guest))
        guard let network = vmnet_network_create(config, &result) else {
            throw ReservationFailure(subnet: machine.subnet, code: result.rawValue)
        }
        // The attachment retains its network for the lifetime of the VM.
        defer { release(network) }
        let device = VZVirtioNetworkDeviceConfiguration()
        device.macAddress = mac
        device.attachment = VZVmnetNetworkDeviceAttachment(network: network)
        return device
    }
}
