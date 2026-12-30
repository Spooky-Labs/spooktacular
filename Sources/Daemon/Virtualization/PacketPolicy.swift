import Foundation

/// Ethernet II and IPv4 only. This runs on the relay queue before either write.
/// No IP options, encapsulation, fragmentation or implicit DNS/proxy access.
struct PacketPolicy {
    private struct Endpoint: Hashable {
        let remote: UInt32
        let port: UInt16
        let proto: UInt8
    }
    private struct Flow: Hashable {
        let endpoint: Endpoint
        let local: UInt16
    }
    private let mac: [UInt8]
    private let guest: UInt32
    private let gateway: UInt32
    private let allowed: [UInt32: [ClosedRange<UInt32>]]
    private let services: Set<UInt32>
    private var flows: [Flow: UInt64] = [:]
    private var nextSweep: UInt64 = 0
    var hostAddresses: Set<UInt32>?

    init(_ machine: Machine) throws {
        try Network.validate(machine)
        guard machine.mode == .restricted, let policy = machine.network?.policy,
              let ip = machine.ip.flatMap(NetworkPolicy.address) else { throw Failure("Missing restricted guest address.") }
        guest = ip
        gateway = (ip & 0xffffff00) | 1
        mac = machine.mac.split(separator: ":").compactMap { UInt8($0, radix: 16) }
        guard mac.count == 6, mac[0] & 1 == 0 else { throw Failure("Invalid guest MAC.") }
        var ranges: [UInt32: [ClosedRange<UInt32>]] = [:]
        for rule in policy.allow {
            guard let range = rule.range else { throw Failure("Invalid policy address.") }
            let key = UInt32(rule.port) << 8 | (rule.transport == .tcp ? 6 : 17)
            ranges[key, default: []].append(range)
        }
        allowed = ranges
        services = Set((policy.services ?? []).map {
            UInt32($0.guestPort) << 8 | ($0.transport == .tcp ? 6 : 17)
        })
    }

    mutating func accepts(_ b: UnsafeRawBufferPointer, outbound: Bool, now: UInt64) -> Bool {
        func word(_ i: Int) -> UInt16 { UInt16(bigEndian: b.loadUnaligned(fromByteOffset: i, as: UInt16.self)) }
        func address(_ i: Int) -> UInt32 { UInt32(bigEndian: b.loadUnaligned(fromByteOffset: i, as: UInt32.self)) }
        guard b.count >= 34, !outbound || b[6..<12].elementsEqual(mac) else { return false }
        if word(12) == 0x0806 {
            guard b.count >= 42, word(14) == 1, word(16) == 0x0800, word(18) == 0x0604,
                  word(20) == 1 || word(20) == 2 else { return false }
            if outbound {
                return b[22..<28].elementsEqual(mac) && (address(28) == guest || address(28) == 0)
                    && (address(38) == gateway || address(38) == guest)
            }
            return address(28) == gateway && address(38) == guest
        }
        guard word(12) == 0x0800, b[14] == 0x45, word(20) & 0xbfff == 0 else { return false }
        let length = Int(word(16)), proto = b[23]
        guard length >= 28, length <= 1500, length + 14 <= b.count else { return false }
        let src = address(26), dst = address(30), sport = word(34), dport = word(36)
        if proto == 17 {
            guard Int(word(38)) == length - 20 else { return false }
            if outbound && sport == 68 && dport == 67 {
                return (src == 0 || src == guest) && (dst == .max || dst == gateway)
            }
            if !outbound && sport == 67 && dport == 68 {
                return src == gateway && (dst == guest || dst == .max)
            }
        } else if proto == 6 {
            guard length >= 40, b[46] >> 4 >= 5, Int(b[46] >> 4) * 4 <= length - 20 else { return false }
        } else { return false }
        guard (outbound ? src : dst) == guest, sport != 0, dport != 0 else { return false }
        let remote = outbound ? dst : src
        let endpoint = Endpoint(remote: remote, port: outbound ? dport : sport, proto: proto)
        let flow = Flow(endpoint: endpoint, local: outbound ? sport : dport)
        let service = remote == gateway && services.contains(UInt32(flow.local) << 8 | UInt32(proto))
        let key = UInt32(endpoint.port) << 8 | UInt32(proto)
        guard service || (hostAddresses?.contains(remote) == false &&
            allowed[key]?.contains(where: { $0.contains(remote) }) == true) else { return false }
        if now >= nextSweep {
            flows = flows.filter { $0.value > now }
            nextSweep = now + 10
        }
        if flows[flow, default: 0] <= now {
            guard service != outbound, flows.count < 4096,
                  proto == 17 || b[47] & 0x17 == 2 else { return false }
        }
        if proto == 6 && b[47] & 4 != 0 { flows.removeValue(forKey: flow) }
        else { flows[flow] = now + (proto == 6 ? 300 : 30) }
        return true
    }
}
