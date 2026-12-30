import Foundation

/// Host-owned policy. A remote launch selects only its name.
struct NetworkPolicy: Codable, Equatable, Sendable {
    enum Transport: String, Codable { case tcp, udp }

    struct Destination: Codable, Equatable, Sendable {
        let address: String
        let port: UInt16
        let transport: Transport

        var range: ClosedRange<UInt32>? {
            let parts = address.split(separator: "/", omittingEmptySubsequences: false)
            guard (1...2).contains(parts.count), let ip = NetworkPolicy.address(String(parts[0])) else { return nil }
            let suffix = parts.count == 2 ? String(parts[1]) : "32"
            guard let prefix = Int(suffix), (1...32).contains(prefix), String(prefix) == suffix else { return nil }
            let host = UInt32.max >> prefix
            guard ip & host == 0 else { return nil }
            return ip...(ip | host)
        }
    }

    struct Service: Codable, Equatable, Sendable {
        let name: String
        let transport: Transport
        let hostPort: UInt16
        let guestPort: UInt16
        var bind: String?
        var tunnel: Bool?
        var address: String { bind ?? "127.0.0.1" }
    }

    let name: String
    let allow: [Destination]
    var services: [Service]?

    static func address(_ value: String) -> UInt32? {
        var ip = in_addr()
        guard !value.utf8.contains(0), inet_pton(AF_INET, value, &ip) == 1 else { return nil }
        let number = UInt32(bigEndian: ip.s_addr)
        guard [24, 16, 8, 0].map({ String((number >> $0) & 255) }).joined(separator: ".") == value else { return nil }
        return number
    }

    // Reject the entire rule if any part covers a private, special-use or metadata address.
    private static let excluded: [ClosedRange<UInt32>] = [
        0...0x00ffffff, 0x0a000000...0x0affffff, 0x64400000...0x647fffff,
        0x7f000000...0x7fffffff, 0xa83f8110...0xa83f8110, 0xa9fe0000...0xa9feffff,
        0xac100000...0xac1fffff, 0xc0000000...0xc00000ff, 0xc0000200...0xc00002ff,
        0xc0a80000...0xc0a8ffff, 0xc6120000...0xc613ffff, 0xc6336400...0xc63364ff,
        0xcb007100...0xcb0071ff, 0xe0000000...UInt32.max
    ]

    func validate() throws {
        guard validIdentifier(name), allow.count <= 256, (services ?? []).count <= 16 else {
            throw Failure("Check the policy name and limits of 256 destinations and 16 services.", code: 2)
        }
        var destinations = Set<String>()
        for item in allow {
            guard item.port > 0, let range = item.range, !Self.excluded.contains(where: range.overlaps),
                  destinations.insert("\(range)/\(item.transport)/\(item.port)").inserted else {
                throw Failure("Use distinct public IPv4 addresses or canonical public CIDRs with a TCP or UDP port.", code: 2)
            }
        }
        var names = Set<String>(), listeners = Set<String>()
        for item in services ?? [] {
            guard item.tunnel != true || (item.transport == .tcp && item.address == "127.0.0.1"),
                  validIdentifier(item.name), names.insert(item.name).inserted,
                  item.hostPort >= 1024, item.guestPort > 0, let ip = Self.address(item.address),
                  ip == 0x7f000001 || ip >> 24 == 10 || ip >> 20 == 0xac1 || ip >> 16 == 0xc0a8,
                  listeners.insert("\(item.address)/\(item.transport)/\(item.hostPort)").inserted else {
                throw Failure("Use unique service names, a loopback or private IPv4 bind address and an unprivileged host port.", code: 2)
            }
        }
    }

    static func load(_ url: URL) throws -> Self {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: 65537) ?? Data()
        guard data.count <= 65536, let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure("Use a JSON policy up to 64 KiB.", code: 2)
        }
        try checkKeys(object)
        let policy: Self
        do {
            policy = try JSONDecoder().decode(Self.self, from: data)
        } catch is DecodingError {
            throw Failure("Invalid network policy. Check field types, required fields and numeric ports.", code: 2)
        }
        try policy.validate()
        return policy
    }

    static func checkKeys(_ object: [String: Any]) throws {
        guard Set(object.keys).isSubset(of: ["name", "allow", "services"]),
              let entries = object["allow"] as? [[String: Any]],
              entries.allSatisfy({ Set($0.keys) == ["address", "port", "transport"] }),
              let services = (object["services"] ?? []) as? [[String: Any]],
              services.allSatisfy({ Set($0.keys).isSubset(of: ["name", "transport", "guestPort", "hostPort", "bind", "tunnel"]) }) else {
            throw Failure("Check the policy fields and specify allow, even when empty.", code: 2)
        }
        for (section, rules) in [("allow", entries), ("services", services)] {
            for (index, rule) in rules.enumerated() {
                guard let value = rule["transport"] as? String, Transport(rawValue: value) != nil else {
                    throw Failure("Use tcp or udp for \(section)[\(index)].transport.", code: 2)
                }
            }
        }
    }
}

struct NetworkTraffic: Codable, Sendable {
    var sent: UInt64 = 0
    var received: UInt64 = 0
    var denied: UInt64 = 0
    var errors: UInt64 = 0
    var listening: [String] = []
}
