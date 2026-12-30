import Foundation
import Virtualization
import vmnet

/// Chooses nonoverlapping guest subnets and constructs the requested native attachments.
///
/// Separate DHCP reservations give the host predictable addresses. They do not enforce a firewall policy between guests.
enum Network {
    private static let pools = ["192.168", "172.30", "10.231"]
    private static let subnetIndices = 64...254

    /// Accept only canonical prefixes that the allocator can issue.
    static func validSubnet(_ subnet: String) -> Bool {
        guard let dot = subnet.lastIndex(of: "."), pools.contains(String(subnet[..<dot])) else { return false }
        let suffix = subnet[subnet.index(after: dot)...]
        guard let index = Int(suffix) else { return false }
        return subnetIndices.contains(index) && String(index) == suffix
    }

    // Swift imports vmnet's CF_RETURNS_RETAINED handles as OpaquePointer,
    // so ARC doesn't balance the create calls for us.
    private static func release(_ handle: OpaquePointer) {
        Unmanaged<AnyObject>.fromOpaque(UnsafeRawPointer(handle)).release()
    }

    /// Reads IPv4 routes, including VPN destinations, using Darwin's sysctl(3) routing table.
    ///
    /// - Throws: An error if the kernel cannot supply a complete snapshot.
    static func routes() throws -> [Route] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, AF_INET, NET_RT_DUMP, 0]
        let count = UInt32(mib.count)
        // Routes can change between the sizing call and the read. Never use a partial dump.
        for _ in 0..<3 {
            var size = 0
            guard sysctl(&mib, count, nil, &size, nil, 0) == 0 else { break }
            var data = Data(count: size)
            let result = data.withUnsafeMutableBytes { buffer in
                sysctl(&mib, count, buffer.baseAddress, &size, nil, 0)
            }
            if result == 0 {
                data.count = size
                return try decodeRoutes(data)
            }
            if errno != ENOMEM { break }
        }
        throw Failure("Cannot read the IPv4 routing table.")
    }

    /// Decodes a Darwin NET_RT_DUMP snapshot in route(4) address order.
    ///
    /// The kernel pads socket addresses to four bytes and omits trailing zero bytes from masks.
    static func decodeRoutes(_ data: Data) throws -> [Route] {
        try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            let invalid = Failure("Invalid IPv4 routing table snapshot.")
            let headerSize = MemoryLayout<rt_msghdr>.size
            let addressOffset = MemoryLayout<sockaddr_in>.offset(of: \.sin_addr)!
            var routes = [Route]()
            var offset = 0
            while offset < bytes.count {
                guard bytes.count - offset >= headerSize else { throw invalid }
                let header = bytes.loadUnaligned(fromByteOffset: offset, as: rt_msghdr.self)
                let end = offset + Int(header.rtm_msglen)
                guard header.rtm_version == RTM_VERSION, end >= offset + headerSize, end <= bytes.count else { throw invalid }
                var cursor = offset + headerSize
                offset = end
                // Ignore cache entries derived from another route, keeping explicit /32 routes.
                if header.rtm_flags & RTF_WASCLONED != 0 { continue }
                var destination: UInt32?
                var mask: UInt32?
                for index in 0...RTAX_NETMASK where header.rtm_addrs & (1 << index) != 0 {
                    guard cursor < end else { throw invalid }
                    let length = Int(bytes[cursor])
                    let next = cursor + max(4, (length + 3) & ~3)
                    guard next <= end else { throw invalid }
                    if index == RTAX_DST {
                        guard length >= addressOffset + 4, bytes[cursor + 1] == AF_INET else { throw invalid }
                        destination = UInt32(bigEndian: bytes.loadUnaligned(fromByteOffset: cursor + addressOffset, as: UInt32.self))
                    } else if index == RTAX_NETMASK {
                        var value: UInt32 = 0
                        for byte in 0..<4 {
                            value <<= 8
                            if addressOffset + byte < length { value |= UInt32(bytes[cursor + addressOffset + byte]) }
                        }
                        mask = value
                    }
                    cursor = next
                }
                if header.rtm_flags & RTF_HOST != 0 { mask = .max }
                guard let destination, let mask else { throw invalid }
                if let route = Route(address: destination, netmask: mask) { routes.append(route) }
            }
            return routes
        }
    }

    /// An IPv4 route normalized for overlap checks against a proposed /24.
    struct Route {
        /// The masked address in host byte order.
        let base: UInt32
        /// The route mask capped at a /24 for subnet comparison.
        let mask: UInt32

        /// Accepts host-order values, ignoring default routes and VPN split defaults.
        init?(address: UInt32, netmask: UInt32) {
            guard netmask != 0, netmask != 0x8000_0000 else { return nil }
            mask = netmask & 0xffff_ff00
            base = address & mask
        }

        /// Reports whether this route overlaps the proposed prefix, treating malformed prefixes as conflicts.
        func intersects(_ prefix: String) -> Bool {
            var ip = in_addr()
            guard inet_pton(AF_INET, prefix + ".0", &ip) == 1 else { return true }
            return UInt32(bigEndian: ip.s_addr) & mask == base
        }
    }

    /// Selects the first free /24 across the configured private address pools.
    ///
    /// - Parameters:
    ///   - taken: Prefixes already assigned to saved guests.
    ///   - destinations: Optional numeric routes. The host table is read when omitted.
    /// - Returns: The first three IPv4 octets of the chosen subnet.
    /// - Throws: An error if route inspection fails or the address pools are exhausted.
    static func allocate(excluding taken: Set<String>, destinations: [Route]? = nil) throws -> String {
        let used = try destinations ?? routes()
        for pool in pools {
            for index in subnetIndices {
                let candidate = "\(pool).\(index)"
                if !taken.contains(candidate) && !used.contains(where: { $0.intersects(candidate) }) {
                    return candidate
                }
            }
        }
        throw Failure("No free guest subnet in the configured address pools.")
    }

    /// The first attachment owns the shared vmnet reference. Its lifetime follows
    /// this Mac's active sessions. All DHCP reservations precede activation.
    @MainActor final class Group {
        let name: String
        let members: [Machine]
        private var first: VZVmnetNetworkDeviceAttachment?
        // vmnet freezes DHCP reservations when a network starts. Reserve spare MAC/IP
        // pairs up front only for host-approved, managed private groups.
        private var spare = [Int: Machine]()
        static let slots = 10...25

        init(name: String, members: [Machine]) throws {
            guard let prefix = members.first?.prefix, !members.isEmpty,
                  Set(members.compactMap(\.ip)).count == members.count,
                  Set(members.map { $0.mac.lowercased() }).count == members.count else {
                throw Failure("Missing or duplicate private network reservations.")
            }
            for member in members {
                try Network.validate(member)
                guard member.mode == .privateLAN, member.network?.group == name, member.prefix == prefix,
                      member.network?.pooled == members.first?.network?.pooled else {
                    throw Failure("Inconsistent private network membership.")
                }
            }
            self.name = name
            self.members = members
            if let seed = members.first, seed.network?.pooled == true {
                let used = Set(members.compactMap(\.groupAddress))
                guard used.isSubset(of: Self.slots) else { throw Failure("Invalid managed private lease.") }
                for address in Self.slots where !used.contains(address) {
                    var lease = seed
                    lease.groupAddress = address
                    lease.mac = VZMACAddress.randomLocallyAdministered().string
                    spare[address] = lease
                }
            }
        }

        func lease(for machine: inout Machine, excluding used: Set<Int>) throws {
            guard machine.network?.pooled == true,
                  let index = spare.keys.sorted().first(where: { !used.contains($0) }),
                  let lease = spare[index] else { throw Failure("No spare private lease. Stop the group before adding more members.") }
            machine.mac = lease.mac
            machine.groupAddress = index
            machine.hostOnlySubnet = lease.prefix
        }

        func deviceAttachment(for machine: Machine) throws -> VZVmnetNetworkDeviceAttachment {
            let lease = machine.groupAddress.flatMap { spare[$0] }
            let reserved = lease?.mac == machine.mac && lease?.sameNetwork(as: machine) == true
            guard reserved || members.contains(where: {
                $0.name == machine.name && $0.mac == machine.mac &&
                $0.instanceID == machine.instanceID && $0.sameNetwork(as: machine)
            }) else { throw Failure("Private membership changed. Stop the group before restarting.") }
            if let first { return VZVmnetNetworkDeviceAttachment(network: first.network) }
            let device = try Network.attachment(members + spare.values)
            first = device
            return device
        }
    }

    /// Reject inconsistent records before constructing any attachments.
    static func validate(_ machine: Machine) throws {
        try machine.network?.validate()
        guard (machine.mode == .shared) == (machine.subnet != nil),
              ([.dual, .restricted, .hostOnly, .privateLAN].contains(machine.mode)) == (machine.hostOnlySubnet != nil),
              (machine.mode == .dual) == (machine.management != nil),
              machine.management.map({ validSubnet($0.prefix) && $0.prefix != machine.prefix &&
                  GuestNetwork.usableAdapter($0.mac.lowercased()) && $0.mac.lowercased() != machine.mac.lowercased() }) ?? true,
              (machine.mode == .privateLAN) == (machine.groupAddress != nil),
              machine.groupAddress.map({ (10...254).contains($0) }) ?? true,
              machine.network?.address == nil || machine.network?.address == machine.ip,
              machine.prefix.map(validSubnet) ?? true else {
            throw Failure("Invalid network reservation for \(machine.name).")
        }
    }

    @MainActor static func devices(for machine: Machine, group: Group? = nil, relay: NetworkRelay? = nil) throws -> [VZVirtioNetworkDeviceConfiguration] {
        try validate(machine)
        guard machine.mode != .none else { return [] }
        guard let mac = VZMACAddress(string: machine.mac) else { throw Failure("Invalid network MAC address.") }
        let device = VZVirtioNetworkDeviceConfiguration()
        device.macAddress = mac
        if machine.mode == .restricted {
            guard let relay, relay.matches(machine) else { throw Failure("Missing network policy enforcement.") }
            device.attachment = VZFileHandleNetworkDeviceAttachment(fileHandle: relay.guest)
        } else if let group {
            device.attachment = try group.deviceAttachment(for: machine)
        } else {
            // A new VM can be validated/installed before its group is started.
            device.attachment = try attachment([machine])
        }
        guard machine.management != nil else { return [device] }
        return try [device] + devices(for: adapter(1, of: machine))
    }

    /// Reattach only the failed interface. Its sibling may still own the other vmnet subnet.
    static func adapter(_ index: Int, of machine: Machine) throws -> Machine {
        try validate(machine)
        if index == 0 {
            guard machine.mode == .dual else { return machine }
            var primary = machine
            primary.network = GuestNetwork(mode: .shared)
            primary.subnet = machine.hostOnlySubnet
            primary.hostOnlySubnet = nil
            primary.management = nil
            return primary
        }
        guard index == 1, let management = machine.management else { throw Failure("Unknown VM adapter.") }
        var secondary = machine
        secondary.network = GuestNetwork(mode: .hostOnly)
        secondary.hostOnlySubnet = management.prefix
        secondary.mac = management.mac
        secondary.management = nil
        return secondary
    }

    static func attachment(_ members: [Machine]) throws -> VZVmnetNetworkDeviceAttachment {
        guard let first = members.first, let subnet = first.prefix else { throw Failure("Missing network reservation.") }
        let hostOnly = first.mode == .hostOnly || first.mode == .privateLAN
        func check(_ result: vmnet_return_t) throws {
            guard result == .VMNET_SUCCESS else {
                throw Failure("vmnet failed (\(result.rawValue)) on \(subnet).0/24.")
            }
        }
        var result = vmnet_return_t.VMNET_SUCCESS
        guard let config = vmnet_network_configuration_create(hostOnly ? .VMNET_HOST_MODE : .VMNET_SHARED_MODE, &result) else {
            throw Failure("Cannot configure vmnet (\(result.rawValue)). Check com.apple.developer.networking.vmnet.")
        }
        defer { release(config) }
        if first.mode == .restricted {
            vmnet_network_configuration_disable_nat66(config)
            vmnet_network_configuration_disable_dns_proxy(config)
            vmnet_network_configuration_disable_router_advertisement(config)
        }
        if hostOnly {
            vmnet_network_configuration_disable_nat44(config)
            vmnet_network_configuration_disable_nat66(config)
            vmnet_network_configuration_disable_dns_proxy(config)
            vmnet_network_configuration_disable_router_advertisement(config)
        }
        // vmnet.h specifies the host's address here, which is also the shared-mode router.
        var gateway = in_addr(), mask = in_addr(), guest = in_addr()
        guard inet_pton(AF_INET, subnet + ".1", &gateway) == 1,
              inet_pton(AF_INET, "255.255.255.0", &mask) == 1 else { throw Failure("Invalid network configuration.") }
        try check(vmnet_network_configuration_set_ipv4_subnet(config, &gateway, &mask))
        for member in members {
            guard let ip = member.ip, let mac = VZMACAddress(string: member.mac),
                  inet_pton(AF_INET, ip, &guest) == 1 else { throw Failure("Invalid DHCP reservation.") }
            var hardware = mac.ethernetAddress
            try check(vmnet_network_configuration_add_dhcp_reservation(config, &hardware, &guest))
        }
        guard let network = vmnet_network_create(config, &result) else {
            throw Failure("Cannot reserve \(subnet).0/24 (vmnet error \(result.rawValue)). Check vmnet signing and subnet conflicts.")
        }
        // The attachment retains its network for the lifetime of the VM.
        defer { release(network) }
        return VZVmnetNetworkDeviceAttachment(network: network)
    }
}
