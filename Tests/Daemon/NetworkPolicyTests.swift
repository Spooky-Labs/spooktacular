import Foundation
import Testing
@testable import SpookCore

@Suite("Restricted networking")
struct NetworkPolicyTests {
    private func filter(address: String = "1.1.1.1") throws -> PacketPolicy {
        var record = sample()
        record.subnet = nil
        record.hostOnlySubnet = "192.168.64"
        record.network = GuestNetwork(mode: .restricted, policy: NetworkPolicy(name: "build", allow: [
            .init(address: address, port: 53, transport: .udp),
            .init(address: "1.1.1.1", port: 443, transport: .tcp)
        ], services: [.init(name: "mcp", transport: .tcp, hostPort: 9000, guestPort: 8080)]))
        var filter = try PacketPolicy(record)
        filter.hostAddresses = []
        return filter
    }

    private func packet(tcp: Bool = false, inbound: Bool = false, service: Bool = false) -> [UInt8] {
        var b = [UInt8](repeating: 0, count: tcp ? 54 : 42)
        b[6..<12] = [2, 0, 0, 0, 0, 1]
        b[12] = 8
        b[14] = 0x45
        b[17] = tcp ? 40 : 28
        b[23] = tcp ? 6 : 17
        b[26..<30] = [192, 168, 64, 10]
        b[30..<34] = service ? [192,168,64,1] : [1,1,1,1]
        b[34..<36] = service ? [31,144] : [100,10]
        b[36..<38] = service ? [100,10] : (tcp ? [1,187] : [0,53])
        if tcp {
            b[46] = 0x50
            b[47] = inbound == service ? 2 : 0x12
        } else { b[39] = 8 }
        if inbound {
            for i in 26..<30 { b.swapAt(i,i+4) }
            b.swapAt(34,36)
            b.swapAt(35,37)
        }
        return b
    }

    @Test(arguments: [false, true])
    func replyRequiresLiveFlow(tcp: Bool) throws {
        var gate = try filter()
        let reply = packet(tcp: tcp, inbound: true)
        let request = packet(tcp: tcp)
        #expect(!permits(&gate, reply, outbound: false))
        #expect(permits(&gate, request))
        #expect(permits(&gate, reply, outbound: false))
        #expect(!permits(&gate, reply, outbound: false, second: 320))
        gate.hostAddresses = [0x01010101]
        #expect(!permits(&gate, request))
        gate.hostAddresses = nil
        #expect(!permits(&gate, request))
    }

    @Test func publishedServiceOnlyAcceptsHostInitiatedFlow() throws {
        var gate = try filter()
        let reply = packet(tcp: true, service: true)
        var syn = packet(tcp: true, inbound: true, service: true)
        #expect(!permits(&gate, reply))
        #expect(permits(&gate, syn, outbound: false))
        #expect(permits(&gate, reply))
        var peer = syn
        peer[29] = 2
        #expect(!permits(&gate, peer, outbound: false))
        syn[37] += 1
        #expect(!permits(&gate, syn, outbound: false))
    }

    @Test func truncatedFrames() throws {
        var gate = try filter()
        let good = packet()
        for size in 0..<good.count {
            #expect(!permits(&gate, Array(good.prefix(size))))
        }
        #expect(permits(&gate, good))
    }

    @Test(arguments: [(6,4),(12,0x86),(12,0x81),(14,0x46),(17,255),(20,0x20),
                      (21,1),(23,1),(29,11),(32,2),(37,54),(39,255)])
    func spoofedFrames(index: Int, value: Int) throws {
        var gate = try filter()
        var bad = packet()
        bad[index] = UInt8(value)
        #expect(!permits(&gate, bad))
    }

    @Test func cidrLimitsProtocolAddressAndHost() throws {
        var gate = try filter(address: "1.1.1.0/25")
        var frame = packet()
        frame[33] = 127
        #expect(permits(&gate, frame))
        gate.hostAddresses = [0x0101017f]
        #expect(!permits(&gate, frame))
        gate.hostAddresses = []
        frame[33] = 128
        #expect(!permits(&gate, frame))
        var tcp = packet(tcp: true)
        tcp[33] = 2
        #expect(!permits(&gate, tcp))
    }

    @Test(arguments: ["168.63.0.0/16", "8.0.0.0/6", "192.0.0.0/8", "1.1.1.1/24",
                      "1.1.1.1/032", "1.1.1.0/", "1.1.1.0/33", "127.0.0.1", "169.254.169.254", "10.0.0.9", "192.168.64.1", "172.16.0.1",
                      "100.100.100.200", "168.63.129.16", "0.0.0.0", "224.0.0.1", "::1", "1.1.1.1/0", "01.2.3.4"])
    func nonPublic(_ address: String) {
        let policy = NetworkPolicy(name: "ci", allow: [.init(address: address, port: 443, transport: .tcp)])
        #expect(throws: Failure.self) { try policy.validate() }
    }

    @Test(arguments: ["02:00:00:00:00:00","00:00:00:00:00:00","ff:ff:ff:ff:ff:ff","01:02:03:04:05:06"])
    func invalidManagementMAC(_ address: String) {
        #expect(!GuestNetwork.usableAdapter(address))
    }

    @Test(arguments: [#"{"name":"ci","allow":[],"allowAll":true}"#,
                     #"{"name":"ci","allow":[],"services":[{"name":"web","transport":"tcp","hostPort":8080,"guestPort":80,"bind":"0.0.0.0"}]}"#])
    func policyTyposAndUnsafeBinds(body: String) throws {
        let file = try temporaryFile(body)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(throws: Failure.self) { try NetworkPolicy.load(file) }
    }

    @Test @MainActor func dualNetworksReserveAndRecoverIndependently() async throws {
        let host = try Host()
        try await host.call(Request(command: .templateCreate, name: "dev", source: "base"))
        var create = Request(command: .create, name: "worker", source: "base")
        create.network = GuestNetwork(mode: .dual)
        try await host.call(create.wireRequest)
        let record = try await host.status("worker").machine
        let shared = try Network.adapter(0, of: record)
        let local = try Network.adapter(1, of: record)
        try Network.validate(shared)
        try Network.validate(local)
        #expect(shared.mode == .shared && local.mode == .hostOnly)
        #expect(shared.ip == record.ip)
        #expect(local.ip == record.management?.ip)
        #expect(local.ip != shared.ip && local.mac != shared.mac)
        #expect(throws: Failure.self) { try Network.adapter(2, of: record) }
        var collision = Request(command: .create, name: "conflict", source: "base")
        collision.network = GuestNetwork(mode: .hostOnly, address: local.ip)
        await #expect(throws: Failure.self) { try await host.call(collision.wireRequest) }
        var invalid = record
        invalid.management = nil
        #expect(throws: Failure.self) { try Network.validate(invalid) }
        var update = Request(command: .networkSet, name: "worker", expectedInstance: record.instanceID)
        update.network = GuestNetwork(mode: .none)
        try await host.call(update.wireRequest)
        let offline = try await host.status("worker").machine
        #expect(offline.management == nil && offline.prefixes.isEmpty)
        try await host.call(collision.wireRequest)
    }

    @Test @MainActor func networkChangeRetainsExplicitAddressUntilReplaced() async throws {
        var record = sample(subnet: "192.168.90")
        record.instanceID = UUID()
        record.network = GuestNetwork(mode: .shared, address: "192.168.90.42")
        let host = try Host([record])
        var update = Request(command: .networkSet, name: record.name, expectedInstance: record.instanceID)
        for mode in [GuestNetwork.Mode.hostOnly, .restricted, .shared] {
            update.network = GuestNetwork(mode: mode, policy: mode == .restricted ? NetworkPolicy(name: "test", allow: []) : nil)
            try await host.call(update.wireRequest)
            let current = try await host.status().machine
            #expect(current.mode == mode)
            #expect(current.ip == record.ip)
            #expect(current.network?.address == record.network?.address)
        }
        update.network = GuestNetwork(mode: .none)
        try await host.call(update.wireRequest)
        #expect(try await host.status().machine.ip == nil)
    }

    @Test @MainActor func updateRequiresStoppedMatchingInstance() async throws {
        let host = try Host()
        try await host.call(Request(command: .templateCreate, name: "dev", source: "base"))
        var create = Request(command: .create, name: "worker", source: "base")
        create.network = GuestNetwork(mode: .shared, address: "192.168.99.42")
        try await host.call(create.wireRequest)
        let original = try await host.status("worker").machine
        #expect(original.ip == "192.168.99.42")
        var update = Request(command: .networkSet, name: "worker", expectedInstance: UUID())
        update.network = GuestNetwork(mode: .hostOnly, address: "192.168.99.55")
        await #expect(throws: Failure.self) { try await host.call(update.wireRequest) }
        update.expectedInstance = original.instanceID
        try await host.call(Request(command: .run, name: "worker"))
        await #expect(throws: Failure.self) { try await host.call(update.wireRequest) }
        try await host.call(Request(command: .stop, name: "worker", force: true))
        try await host.call(update.wireRequest)
        let updated = try await host.status("worker").machine
        #expect(updated.mode == .hostOnly)
        #expect(updated.ip == "192.168.99.55")
        #expect(updated.mac == original.mac)
        update.network = GuestNetwork(mode: .shared, address: "192.168.64.72")
        await #expect(throws: Failure.self) { try await host.call(update.wireRequest) }
        #expect(try await host.status("worker").machine.ip == updated.ip)
    }

    @Test @MainActor func provisionIntoRunningManagedGroup() async throws {
        let host = try Host()
        try await host.call(Request(command: .templateCreate, name: "dev", source: "base"))
        for name in ["one", "two"] {
            var create = Request(command: .create, name: name, source: "base")
            create.network = GuestNetwork(mode: .privateLAN, group: "lab", pooled: true)
            try await host.call(create.wireRequest)
            try await host.call(Request(command: .run, name: name))
        }
        let a = try await host.status("one").machine
        let b = try await host.status("two").machine
        #expect(a.prefix == b.prefix)
        #expect(a.ip != b.ip)
        #expect(a.mac != b.mac)
        #expect(host.manager.live["one"]?.networkGroup === host.manager.live["two"]?.networkGroup)
    }
}

private func permits(_ filter: inout PacketPolicy, _ packet: [UInt8], outbound: Bool = true, second: UInt64 = 1) -> Bool {
    packet.withUnsafeBytes { filter.accepts($0, outbound: outbound, now: second) }
}
