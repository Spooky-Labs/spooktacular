import Foundation
import Testing
@testable import SpookCore

@Suite("Network requests")
struct NetworkWorkflowTests {
    @Test(arguments: GuestNetwork.Mode.allCases)
    func command(_ mode: GuestNetwork.Mode) throws {
        var cli = testCLI()
        var sent: [Request] = []
        cli.transport = { request, _, _ in sent.append(request); return Response() }
        var args = ["create", "demo", "--network", mode.rawValue, "--from", "seed"]
        if mode == .privateLAN { args += ["--network-group", "team"] }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        if mode == .restricted {
            try JSONEncoder().encode(NetworkPolicy(name: "build", allow: [])).write(to: file)
            args += ["--network-policy", file.path]
        }
        try cli.run(args)
        let request = try #require(sent.first)
        #expect(request.network?.mode == mode)
        #expect(request.network?.group == (mode == .privateLAN ? "team" : nil))
        #expect(request.protocolVersion == (mode == .restricted ? managedNetworkVersion : networkRequestVersion))
    }

    @Test(arguments: [GuestNetwork.Mode.restricted, .privateLAN, .dual], [true, false])
    func localOnlyModeRejectsDedicatedVolume(_ mode: GuestNetwork.Mode, preview: Bool) throws {
        var cli = testCLI()
        cli.transport = { _, _, _ in Issue.record("Contacted the service"); return Response() }
        var args = (preview ? ["--dry-run"] : []) + ["create", "worker", "--from", "base",
            "--storage", "/Volumes/Build", "--network", mode.rawValue]
        let policy = try temporaryFile(#"{"name":"test","allow":[]}"#)
        defer { try? FileManager.default.removeItem(at: policy) }
        if mode == .restricted { args += ["--network-policy", policy.path] }
        if mode == .privateLAN { args += ["--network-group", "team"] }
        let error = try #require(throws: Failure.self) { try cli.run(args) }
        #expect(error.code == 2)
        #expect(error.localizedDescription.contains("local library"))
    }

    @Test(arguments: [
        (#"{"name":"test","allow":[{"address":"1.1.1.1","port":53,"transport":"icmp"}]}"#, "allow[0].transport"),
        (#"{"name":"test","allow":[],"services":[{"name":"web","hostPort":9443,"guestPort":443,"transport":"icmp"}]}"#, "services[0].transport"),
        (#"{"name":"test","allow":[{"address":"1.1.1.1","port":"53","transport":"udp"}]}"#, "numeric ports"),
        ("{", "JSON")
    ])
    func policyErrorsAreUsageErrors(_ body: String, field: String) throws {
        var cli = testCLI()
        cli.transport = { _, _, _ in Issue.record("Contacted the service"); return Response() }
        let policy = try temporaryFile(body)
        defer { try? FileManager.default.removeItem(at: policy) }
        let error = try #require(throws: Failure.self) {
            try cli.run(["--dry-run", "create", "dev", "--network", "restricted", "--network-policy", policy.path])
        }
        #expect(error.code == 2)
        #expect(error.localizedDescription.contains(field))
    }

    @Test(arguments: [["--network","restricted"], ["--network","bridged"], ["--network","unsafe"], ["--network", "private"], ["--network-group", "lab"]])
    func reject(_ args: [String]) throws {
        var cli = testCLI()
        cli.transport = { _, _, _ in Issue.record("Unexpected service call"); return Response() }
        #expect(throws: Failure.self) { try cli.run(["create","demo"] + args) }
    }

    @Test(arguments: [["create", "demo", "--from", "seed"], ["network", "set", "demo"]])
    func unsupportedInterface(_ command: [String]) {
        var cli = testCLI()
        cli.transport = { _, _, _ in Issue.record("Unexpected service call"); return Response() }
        #expect {
            try cli.run(command + ["--network", "shared", "--bridge-interface", "en0"])
        } throws: { error in
            (error as? Failure)?.code == 2 && error.localizedDescription.contains("--bridge-interface")
        }
    }

    @Test func unsupportedNetworkCannotLaunchAsShared() throws {
        let profile = ConnectProfile(kind: .launch, source: "seed", instance: UUID(), os: "macos", diskGiB: 64)
        var launch = Spooktacular_Server_V1alpha1_LaunchConfiguration()
        #expect(try profile.network(for: launch) == nil)
        launch.networkMode = "bridged"
        #expect(throws: ConnectProblem.self) { _ = try profile.network(for: launch) }
    }

    @Test func unsupportedNetworkPreviewNeverSendsAChange() throws {
        var cli = testCLI()
        cli.transport = { _, _, _ in Issue.record("Unexpected service call"); return Response() }
        let failure = try #require(throws: Failure.self) {
            try cli.run(["--dry-run", "network", "set", "dev", "--network", "host-only"])
        }
        #expect(failure.code == 2)
        #expect(failure.localizedDescription.contains("--dry-run"))
    }

    @Test("Missing IP reservations never print a fabricated address")
    func missingAddress() throws {
        var machine = sample()
        machine.subnet = nil
        machine.network = GuestNetwork(mode: .none)
        var cli = testCLI()
        cli.transport = { _, _, _ in Response(machines: [Status(machine: machine, state: "running")]) }
        #expect {
            try cli.run(["ip", machine.name])
        } throws: { error in
            (error as? Failure)?.code == 3
        }
    }
}
