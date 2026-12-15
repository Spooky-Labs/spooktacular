import Foundation
import Virtualization
import vmnet

enum Network {
    // Swift imports vmnet's CF_RETURNS_RETAINED handles as OpaquePointer,
    // so ARC doesn't balance the create calls for us.
    private static func release(_ handle: OpaquePointer) {
        Unmanaged<AnyObject>.fromOpaque(UnsafeRawPointer(handle)).release()
    }

    // Reject candidate subnets containing a local address. vmnet also checks
    // resource conflicts when reserving the network at startup.
    static func allocate(excluding taken: Set<String>) throws -> String {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0 else { throw Failure("Cannot enumerate network interfaces.") }
        defer { freeifaddrs(addresses) }
        var prefixes = taken
        var cursor = addresses
        while let entry = cursor?.pointee {
            cursor = entry.ifa_next
            guard let address = entry.ifa_addr, address.pointee.sa_family == AF_INET else { continue }
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(address, socklen_t(address.pointee.sa_len), &buffer,
                           socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0 {
                prefixes.insert(String(cString: buffer).split(separator: ".").prefix(3).joined(separator: "."))
            }
        }
        for index in 64...254 {
            let candidate = "192.168.\(index)"
            if !prefixes.contains(candidate) { return candidate }
        }
        throw Failure("No free guest subnet in the configured address pool.")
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
            throw Failure("Cannot reserve \(machine.subnet).0/24 (\(result.rawValue)). Check vmnet signing and subnet conflicts.")
        }
        // The attachment retains its network for the lifetime of the VM.
        defer { release(network) }
        let device = VZVirtioNetworkDeviceConfiguration()
        device.macAddress = mac
        device.attachment = VZVmnetNetworkDeviceAttachment(network: network)
        return device
    }
}
