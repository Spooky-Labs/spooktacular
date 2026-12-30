import Foundation
import Testing
@testable import SpookCore

@Suite("Guest network policy")
struct GuestNetworkTests {
    @Test("A legacy record retains its address and contains no new mode")
    func legacy() throws {
        let json = try JSONEncoder().encode(sample())
        let object = try #require(JSONSerialization.jsonObject(with: json) as? [String: Any])
        #expect(object["network"] == nil)
        let machine = try JSONDecoder().decode(Machine.self, from: json)
        try Network.validate(machine)
        #expect(machine.mode == .shared)
        #expect(machine.ip == "192.168.64.10")
    }

    @Test("Old protocols cannot ignore network intent")
    @MainActor func protocolFence() async throws {
        let host = try Host()
        var request = Request(command: .create, name: "other", source: "base")
        request.network = GuestNetwork(mode: .none)
        for version in [spookProtocolVersion, guardedRequestVersion] {
            request.protocolVersion = version
            await #expect {
                try await host.call(request)
            } throws: { error in
                error.localizedDescription.contains("protocol version")
            }
        }
        #expect(try await host.call(Request(command: .ps)).machines.count == 1)
    }

    @Test("Clones retain only the selected network", arguments: [GuestNetwork.Mode.none, .hostOnly, .shared])
    @MainActor func clone(_ mode: GuestNetwork.Mode) async throws {
        let host = try Host()
        try await host.call(Request(command: .templateCreate, name: "dev", source: "base"))
        var request = Request(command: .create, name: "worker", source: "base")
        request.network = GuestNetwork(mode: mode)
        let result = try await host.call(request.wireRequest)
        try #require(result.error == nil)
        let record = try await host.status("worker").machine
        try Network.validate(record)
        #expect(record.mode == mode)
        #expect(record.subnet == (mode == .shared ? "192.168.65" : nil))
        #expect(record.hostOnlySubnet == (mode == .hostOnly ? "192.168.65" : nil))
        #expect(record.ip == (mode == .none ? nil : "192.168.65.10"))
        if mode == .none {
            #expect(try Network.devices(for: record).isEmpty)
            // Disconnected guests don't burn a subnet or produce a fake IP.
            try await host.call(Request(command: .create, name: "second", source: "base"))
            #expect(try await host.status("second").machine.ip == "192.168.65.10")
        }
    }

    @Test("Network mode cannot override an incompatible saved reservation")
    func corruptRecord() throws {
        var machine = sample()
        machine.network = GuestNetwork(mode: .none)
        #expect(throws: Failure.self) { try Network.validate(machine) }
        machine.network = GuestNetwork(mode: .hostOnly)
        #expect(throws: Failure.self) { try Network.validate(machine) }
    }

    @Test("An unsupported network cannot decode as shared NAT")
    func unsupportedNetwork() {
        let data = Data(#"{"mode":"bridged","interface":"en0"}"#.utf8)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(GuestNetwork.self, from: data) }
    }

    @Test("Peers share one reservation set until the last stop")
    @MainActor func privateNetwork() async throws {
        let host = try Host()
        try await host.call(Request(command: .templateCreate, name: "dev", source: "base"))
        func clone(_ name: String, group: String) async throws {
            var request = Request(command: .create, name: name, source: "base")
            request.network = GuestNetwork(mode: .privateLAN, group: group)
            try await host.call(request.wireRequest)
        }
        try await clone("one", group: "lab")
        try await clone("two", group: "lab")
        try await clone("other", group: "qa")
        #expect(try await host.status("one").machine.ip == "192.168.65.10")
        #expect(try await host.status("two").machine.ip == "192.168.65.11")
        #expect(try await host.status("other").machine.ip == "192.168.66.10")
        try await host.call(Request(command: .run, name: "one"))
        let group = try #require(host.manager.live["one"]?.networkGroup)
        #expect(Set(group.members.map(\.name)) == ["one", "two"])
        await #expect(throws: Failure.self) { try await clone("third", group: "lab") }
        try await host.call(Request(command: .run, name: "two"))
        #expect(host.manager.live["two"]?.networkGroup === group)
        for name in ["one", "two"] {
            try await host.call(Request(command: .stop, name: name, force: true))
        }
        try await clone("third", group: "lab")
        #expect(try await host.status("third").machine.ip == "192.168.65.12")
    }

    @Test("Local snapshots cannot change network authority")
    @MainActor func snapshot() async throws {
        let host = try Host()
        try await host.call(Request(command: .templateCreate, name: "dev", source: "base"))
        var request = Request(command: .create, name: "tool", source: "base")
        request.network = GuestNetwork(mode: .hostOnly)
        try await host.call(request.wireRequest)
        try await host.call(Request(command: .snapshotCreate, name: "tool", source: "before"))
        let restore = Request(command: .snapshotRestore, name: "tool", source: "before", force: true)
        try await host.call(restore)
        var record = try await host.status("tool").machine
        #expect(record.mode == .hostOnly)
        #expect(record.ip == "192.168.65.10")
        record.network = nil
        record.subnet = record.hostOnlySubnet
        record.hostOnlySubnet = nil
        try MachineFiles.save(record, to: host.manager.snapshots.appendingPathComponent("tool/before"))
        await #expect(throws: Failure.self) { try await host.call(restore) }
        #expect(try await host.status("tool").machine.mode == .hostOnly)
    }

    @Test("A clone from an offline local source must choose its own mode")
    @MainActor func restrictedClone() async throws {
        var base = sample()
        base.network = GuestNetwork(mode: .none)
        base.subnet = nil
        let host = try Host([base])
        try await host.call(Request(command: .templateCreate, name: "dev", source: "base"))
        var request = Request(command: .create, name: "tool", source: "base")
        await #expect(throws: Failure.self) { try await host.call(request) }
        request.network = GuestNetwork(mode: .hostOnly)
        try await host.call(request.wireRequest)
        #expect(try await host.status("tool").machine.mode == .hostOnly)
    }
}
