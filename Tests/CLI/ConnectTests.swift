import Foundation
import SwiftProtobuf
import Testing
@testable import SpookCore

private func enrollment() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false,
                                             attributes: [.posixPermissions: 0o700])
    return root
}

@Test(arguments: ["connect https://localhost:7443", "connect run https://localhost", "connect install https://control.example",
                  "connect uninstall"])
func previewConnection(_ command: String) throws {
    var cli = testCLI()
    var messages = [String]()
    cli.output = { messages.append($0) }
    try cli.run(command.split(separator: " ").map(String.init) + ["--dry-run"])
    #expect(cli.pending == nil)
    #expect(messages.count == 1)
    #expect(messages.first?.hasPrefix("Would") == true)
}

@Test(arguments: ["http://host", "https://u:p@host", "https://host/path", "https://host?a", "https://host#f",
                  "https://host:0", "https://host:65536"])
func rejectInvalidEndpoint(_ url: String) throws {
    for words in [["connect"], ["connect", "install"]] {
        var cli = testCLI()
        #expect(throws: Failure.self) { try cli.run(words + [url, "--dry-run"]) }
        #expect(cli.pending == nil)
    }
}

@Test func foregroundAndStatus() throws {
    let root = try enrollment()
    defer { try? FileManager.default.removeItem(at: root) }
    var cli = testCLI()
    try cli.run(["connect", "https://localhost:7443", "--directory", root.path])
    #expect(cli.pending != nil)
    let endpoint = "https://localhost:7443"
    try Data(endpoint.utf8).write(to: root.appendingPathComponent("connected"))
    #expect(ConnectionStatus(root: root).recentEndpoint == nil)
    let fd = open(root.appendingPathComponent("lock").path, O_CREAT | O_RDWR, 0o600)
    defer { close(fd) }
    try #require(fd >= 0 && flock(fd, LOCK_EX | LOCK_NB) == 0)
    #expect(ConnectionStatus(root: root).recentEndpoint == endpoint)
    var output = ""
    cli.output = { output = $0 }
    try cli.run(["connect", "status", "--directory", root.path, "--json"])
    #expect(output.contains("localhost"))
}

private actor SimulatedDaemon {
    static let identity = "B7782789-2739-4794-B706-1C31697CE357"
    let root: URL
    var rows = [Status]()
    var operations = [Request.Command]()
    init(root: URL, installed: Bool) throws {
        self.root = root
        if installed {
            var machine = sample("agent")
            machine.instanceID = UUID(uuidString: Self.identity)
            rows = [Status(machine: machine, state: "stopped")]
        }
    }

    func reply(_ request: Request, _: ContinuousClock.Instant) throws -> Response {
        operations.append(request.command)
        switch request.command {
        case .info: return Response(serviceVersion: spookVersion, volumeFree: 512 * gib,
                                    networkModes: ["host-only", "shared", "none", "restricted"], canShareOperatorDirectory: true)
        case .ps, .inspect: return Response(machines: rows)
        case .create:
            let mode = request.network?.mode ?? .shared
            guard request.protocolVersion == (mode == .restricted ? managedNetworkVersion : request.network == nil ? guardedRequestVersion : networkRequestVersion),
                  request.expectedInstance?.uuidString == Self.identity,
                  request.source == "pristine", request.ephemeral == true,
                  (request.guest == .linux ? request.account == nil : request.account?.remoteLogin == false),
                  request.password == nil, rows.isEmpty else { throw ConnectProblem.denied }
            let machine = Machine(name: request.name, guest: request.guest, user: request.user, cpus: request.cpus ?? 2,
                                  memory: request.memory ?? 4 * gib, disk: request.disk ?? 32 * gib, mac: "02:00:00:00:00:01",
                                  subnet: mode == .shared ? "192.168.64" : nil, network: request.network,
                                  hostOnlySubnet: mode == .hostOnly || mode == .restricted ? "192.168.64" : nil,
                                  firstBoot: request.guest == .macos, ephemeral: true, instanceID: UUID())
            try Network.validate(machine)
            rows = [Status(machine: machine, state: "stopped")]
            return Response(machines: rows)
        case .run, .stop, .rm:
            guard let machine = rows.first?.machine, machine.instanceID == request.expectedInstance,
                  machine.name == request.name, request.protocolVersion == guardedRequestVersion else { throw ConnectProblem.denied }
            if request.command == .run {
                if machine.firstBoot {
                    guard (request.password?.count ?? 0) >= 32 else { throw ConnectProblem.denied }
                    if let share = request.share {
                        try Data(share.utf8).write(to: root.appendingPathComponent("share"), options: .atomic)
                    }
                } else if request.password != nil { throw ConnectProblem.denied }
                let traffic = machine.network?.policy.map { policy in
                    NetworkTraffic(listening: (policy.services ?? []).map(\.name))
                }
                rows = [Status(machine: machine, state: "running", networkState: "attached", traffic: traffic)]
            } else if machine.ephemeral == true {
                guard request.force else { throw ConnectProblem.denied }
                rows.removeAll()
                try Data("removed".utf8).write(to: root.appendingPathComponent("removed"))
            } else {
                guard !request.force, request.command == .stop else { throw ConnectProblem.denied }
                rows = [Status(machine: machine, state: "stopped")]
            }
            return Response()
        default: throw ConnectProblem.denied
        }
    }
}

private func simulator(_ root: URL, _ daemon: SimulatedDaemon) -> ConnectRuntime {
    ConnectRuntime(root: root, transport: { request, deadline in try await daemon.reply(request, deadline) })
}

@Test(arguments: ["macos", "linux"])
func launchClonesPinnedTemplate(os: String) async throws {
    let root = try enrollment()
    defer { try? FileManager.default.removeItem(at: root) }
    let daemon = try SimulatedDaemon(root: root, installed: false)
    let runtime = simulator(root, daemon)
    let id = try #require(UUID(uuidString: SimulatedDaemon.identity))
    var profile = ConnectProfile(kind: .launch, source: "pristine", instance: id, os: os, diskGiB: 64)
    var config = Spooktacular_Server_V1alpha1_LaunchConfiguration()
    config.os = os
    config.diskBytes = 64 * gib
    config.memoryBytes = 8 * gib
    config.vcpus = 4
    config.userData = Data("echo inside-guest".utf8)
    await #expect(throws: ConnectProblem.denied) { try await runtime.provision(profile, launch: config) }
    profile.allowUserData = true
    var invalid = config
    invalid.diskBytes = 32 * gib
    await #expect(throws: ConnectProblem.denied) { try await runtime.provision(profile, launch: invalid) }
    invalid = config
    invalid.os = os == "macos" ? "linux" : "macos"
    await #expect(throws: ConnectProblem.denied) { try await runtime.provision(profile, launch: invalid) }
    #expect(await daemon.operations.isEmpty)
    let machine = try await runtime.provision(profile, launch: config)
    #expect(machine.cpus == 4)
    #expect(machine.memory == config.memoryBytes)
    #expect(machine.disk == config.diskBytes)
    #expect(machine.guest.rawValue == os)
    let instance = try #require(machine.instanceID)
    try await runtime.boot(machine, profile: profile, userData: config.userData)
    let file = runtime.jobDirectory(instance).appendingPathComponent("user-data.sh")
    #expect(try Data(contentsOf: file) == config.userData)
    #expect(await daemon.operations == [.create, .run])
}

@Test func jobUsesGuardedXPC() async throws {
    let root = try enrollment()
    defer { try? FileManager.default.removeItem(at: root) }
    let daemon = try SimulatedDaemon(root: root, installed: false)
    let runtime = simulator(root, daemon)
    let id = try #require(UUID(uuidString: SimulatedDaemon.identity))
    let profile = ConnectProfile(kind: .job, source: "pristine", instance: id, resultOrigin: "https://results.example")
    var job = ConnectJob()
    job.deadline = .init(date: Date().addingTimeInterval(300))
    job.userData = Data("echo ok".utf8)
    job.resultToken = String(repeating: "b", count: 64)
    job.resultURL = "https://results.example/v1/results/other"
    await #expect(throws: ConnectProblem.denied) { try await runtime.cloneJob(profile, id: "one", job: job) }
    #expect(await daemon.operations.isEmpty)
    job.resultURL = "https://results.example/v1/results/one"
    let machine = try await runtime.cloneJob(profile, id: "one", job: job)
    let instance = try #require(machine.instanceID)
    try await runtime.boot(machine, profile: profile, job: job)
    let share = runtime.jobDirectory(instance)
    #expect(try Data(contentsOf: share.appendingPathComponent("spook-job.sh")) == job.userData)
    let binding = ConnectBinding(name: machine.name, profile: "test", generation: 1, instance: instance,
                                 disposable: true, digest: try profile.digest)
    try await runtime.discardJob(binding)
    #expect(!FileManager.default.fileExists(atPath: share.path))
    #expect(await daemon.operations == [.create, .run, .ps, .stop])
}

@Test func restartNeverStopsReplacement() async throws {
    let root = try enrollment()
    defer { try? FileManager.default.removeItem(at: root) }
    let daemon = try SimulatedDaemon(root: root, installed: true)
    let runtime = simulator(root, daemon)
    let profile = ConnectProfile(kind: .job, source: "pristine", instance: UUID(), resultOrigin: "https://results.example")
    var journal = ConnectJournal()
    journal.work["test"] = ConnectBinding(name: "agent", profile: "test", generation: 1, instance: UUID(),
                                         disposable: true, digest: try profile.digest, deadline: Date.distantPast)
    let file = root.appendingPathComponent("state.json")
    try JSONEncoder().encode(journal).write(to: file)
    let controller = try ConnectController(runtime: runtime, profiles: ["test": profile])
    await controller.reapJobs()
    let saved = try JSONDecoder().decode(ConnectJournal.self, from: Data(contentsOf: file))
    #expect(saved.retired?.contains("test") == true)
    #expect(await daemon.operations == [.ps])
}

// Only the test bundle accepts a simulated daemon. Production spook has no
// environment switch, hidden command or alternative path for bypassing XPC.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SPOOK_LOOPBACK_FIXTURE"] != nil))
func connectLoopbackFixture() async throws {
    let env = ProcessInfo.processInfo.environment
    let root = URL(fileURLWithPath: try #require(env["SPOOK_LOOPBACK_FIXTURE"]), isDirectory: true)
    let port = try #require(UInt16(env["SPOOK_LOOPBACK_PORT"] ?? ""))
    let daemon = try SimulatedDaemon(root: root, installed: env["SPOOK_LOOPBACK_MODE"] == "agent")
    let connection = ServerConnection(endpoint: "https://localhost:\(port)",
        runtime: simulator(root.appendingPathComponent("pki/host"), daemon))
    try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask {
            try await connection.run()
            if !Task.isCancelled { Issue.record("Connector stopped before the fixture finished") }
        }
        group.addTask {
            let finish = root.appendingPathComponent("finish").path
            while FileManager.default.fileExists(atPath: root.path) && !FileManager.default.fileExists(atPath: finish) {
                try await Task.sleep(for: .milliseconds(200))
            }
        }
        defer { group.cancelAll() }
        try await group.next()
    }
}

struct ConnectSessionTests {
  @Test func controlCapacityAtStartLimit() {
    let limit = ConnectJournal.startLimit
    let start = ConnectCommand.with { $0.start.workloadID = "task" }
    let stop = ConnectCommand.with { $0.stop.workloadID = "task" }
    let drain = ConnectCommand.with { $0.setDrain.enabled = true }
    #expect(ConnectJournal.canAdmit(start, count: limit - 1))
    #expect(!ConnectJournal.canAdmit(start, count: limit))
    #expect(ConnectJournal.canAdmit(stop, count: limit))
    #expect(ConnectJournal.canAdmit(drain, count: limit))
    #expect(!ConnectJournal.canAdmit(stop, count: limit + ConnectJournal.controlReserve))
  }

  @Test func reconnectPreservesUncertainWorkAndReplayFences() throws {
    var journal = ConnectJournal()
    journal.retired = ["previous"]
    journal.drained = true
    let binding = ConnectBinding(name: "vm", profile: "ci", generation: 1, instance: UUID(),
                                 disposable: true, digest: nil)
    journal.work["active"] = binding
    let stages: [String: ConnectOutcome.Stage] = ["accepted": .accepted, "completed": .completed,
                                                  "failed": .failed, "rejected": .rejected]
    for (id, stage) in stages {
      let result = ConnectOutcome.with { $0.commandID = id; $0.stage = stage }
      journal.commands[id] = .init(digest: Data(), response: try result.serializedData())
    }
    journal.commands["unknown"] = .init(digest: Data(), response: Data([255]))
    journal.begin("first")
    journal = try JSONDecoder().decode(ConnectJournal.self, from: JSONEncoder().encode(journal))
    journal.begin("first")
    #expect(journal.commands.count == 5)
    journal.begin("second")
    #expect(Set(journal.commands.keys) == ["accepted", "failed", "unknown"])
    #expect(journal.work["active"]?.instance == binding.instance)
    #expect(journal.retired == ["previous"])
    #expect(journal.drained)
  }

  func apply(_ c: ConnectCommand, to host: ConnectController) async -> ConnectOutcome? {
    let out = ConnectOutput()
    await host.handle(c, output: out) { _ in throw ConnectProblem.denied }
    out.finish()
    var last: ConnectOutcome?
    try? await out.write { last = $0.result }
    return last
  }
  @Test func fencesAndReplay() async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    let runtime = ConnectRuntime(root: dir)
    let host = try ConnectController(runtime: runtime, profiles: [:])
    try await host.begin("current")
    var c = ConnectCommand.with {
      $0.commandID = String(repeating: "a", count: 32)
      $0.acceptBefore = .init(date: Date().addingTimeInterval(30))
      $0.sessionID = "old"
      $0.setDrain.enabled = true
    }
    #expect(await apply(c, to: host)?.stage == .rejected)
    c.sessionID = "current"
    #expect(await apply(c, to: host)?.stage == .completed)
    let restarted = try ConnectController(runtime: runtime, profiles: [:])
    try await restarted.begin("current")
    #expect(await apply(c, to: restarted)?.stage == .completed)
    c.setDrain.enabled = false
    #expect(await apply(c, to: restarted)?.stage == .rejected)
    c.commandID = String(repeating: "b", count: 32)
    c.acceptBefore = .init(date: Date().addingTimeInterval(-1))
    #expect(await apply(c, to: restarted)?.stage == .rejected)
    c.acceptBefore = .init(date: Date().addingTimeInterval(10))
    c.stop.expectedInstanceID = UUID().uuidString
    c.stop.workloadID = "unknown"
    #expect(await apply(c, to: restarted)?.stage == .rejected)
  }
  @Test func profileHashBindsSource() throws {
    let instance = UUID()
    let a = ConnectProfile(
      kind: .agent, source: "a", instance: instance)
    let b = ConnectProfile(
      kind: .agent, source: "b", instance: instance)
    #expect(try a.digest != b.digest)
  }
}

@Test(arguments: ["http://results.example", "https://user@results.example", "https://host/path",
                  "https://host?query", "https://host#fragment"])
func rejectsUnpinnedOrigins(origin: String) {
  let profile = ConnectProfile(kind: .job, source: "seed", instance: UUID(), resultOrigin: origin)
  #expect(!profile.valid)
}

@Test(arguments: [false, true])
func runnerTicketAfterBoot(cancelDuringFetch: Bool) async throws {
    let root = try enrollment()
    defer { try? FileManager.default.removeItem(at: root) }
    let daemon = try SimulatedDaemon(root: root, installed: false)
    let runtime = simulator(root, daemon)
    let source = try #require(UUID(uuidString: SimulatedDaemon.identity))
    let profile = ConnectProfile(kind: .runner, source: "pristine", instance: source, resultOrigin: "https://runner.example")
    let control = try ConnectController(runtime: runtime, profiles: ["ci": profile])
    try await control.begin("live")
    var command = ConnectCommand()
    command.commandID = String(repeating: "c", count: 32)
    command.sessionID = "live"
    command.acceptBefore = .init(date: Date().addingTimeInterval(30))
    command.start.profileID = "ci"
    command.start.generation = 1
    command.start.profileSha256 = try profile.digest
    command.start.workloadID = "gh-build"
    let out = ConnectOutput()
    let ticket = String(repeating: "d", count: 64)
    let fetching = AsyncStream<Void>.makeStream()
    let waiting = AsyncStream<Void>.makeStream()
    let delivery = Task { [command] in
        defer { fetching.continuation.finish() }
        await control.handle(command, output: out) { request in
            #expect(request.guestRedemption)
            #expect(request.sessionID == "live")
            #expect(await daemon.operations == [.create, .run])
            let instance = await daemon.rows.first?.machine.instanceID?.uuidString
            #expect(request.instanceID == instance)
            if cancelDuringFetch {
                fetching.continuation.yield()
                // Model a transport returning a late reply despite cancellation.
                for await _ in waiting.stream {}
            }
            return ticket
        }
    }
    for await _ in fetching.stream { delivery.cancel() }
    await delivery.value
    out.finish()
    let rows = await daemon.rows
    let instance = try #require(rows.first?.machine.instanceID)
    let dir = runtime.jobDirectory(instance)
    if cancelDuringFetch {
        #expect(!FileManager.default.fileExists(atPath: dir.path))
        let restarted = try ConnectController(runtime: runtime, profiles: ["ci": profile])
        await restarted.reapJobs()
        await restarted.reapJobs()
        #expect(await daemon.rows.isEmpty)
        #expect(await daemon.operations == [.create, .run, .ps, .stop])
        return
    }
    #expect(try String(contentsOf: dir.appendingPathComponent("runner-url"), encoding: .utf8) == "https://runner.example/v1/runners/gh-build")
    #expect(try String(contentsOf: dir.appendingPathComponent("runner-header"), encoding: .utf8) == "Authorization: Bearer " + ticket + "\n")
    let state = try String(contentsOf: root.appendingPathComponent("state.json"), encoding: .utf8)
    #expect(!state.contains(ticket))
}

@Test func connectionChecksServiceBeforeAdvertisingProfiles() throws {
    let connection = ServerConnection(endpoint: "https://localhost", runtime: ConnectRuntime(root: FileManager.default.temporaryDirectory))
    let separate = Response(serviceVersion: spookVersion, canShareOperatorDirectory: false)
    #expect(throws: Failure.self) { try connection.checkService(Response(), profiles: [:]) }
    try connection.checkService(separate, profiles: [:])
    for kind in [ConnectProfile.Kind.job, .runner] {
        let profile = ConnectProfile(kind: kind, source: "seed", instance: UUID(), resultOrigin: "https://results.example")
        #expect(throws: Failure.self) { try connection.checkService(separate, profiles: ["ci": profile]) }
    }
}

@Test func privateEnrollmentAndProfileValidation() throws {
    let root = try enrollment()
    defer { try? FileManager.default.removeItem(at: root) }
    let connection = ServerConnection(endpoint: "https://localhost", runtime: ConnectRuntime(root: root))
    let key = root.appendingPathComponent("host.key")
    for name in ["host.key", "host.pem", "ca.pem"] {
        try Data("fixture".utf8).write(to: root.appendingPathComponent(name))
    }
    try #require(chmod(key.path, 0o644) == 0)
    #expect(throws: Failure.self) { try connection.validateEnrollment() }
    try #require(chmod(key.path, 0o600) == 0)
    try connection.validateEnrollment()
    #expect(try connection.profiles().isEmpty)
    let invalid = #"{"ci":{"source":"seed","kind":"agent","instance":"B7782789-2739-4794-B706-1C31697CE357","publicKey":"ignored"}}"#
    try Data(invalid.utf8).write(to: root.appendingPathComponent("profiles.json"))
    #expect(throws: Failure.self) { try connection.profiles() }
}

@Test(arguments: ["networkUplink", "bridgeInterface", "bridgeAddress"])
func rejectUnsupportedProfileFields(_ field: String) throws {
    let root = try enrollment()
    defer { try? FileManager.default.removeItem(at: root) }
    let connection = ServerConnection(endpoint: "https://localhost", runtime: ConnectRuntime(root: root))
    let file = root.appendingPathComponent("profiles.json")
    var profile: [String: Any] = ["kind": "launch", "source": "seed", "instance": UUID().uuidString,
                                  "os": "macos", "diskGiB": 64, "networkMode": "shared"]
    try JSONSerialization.data(withJSONObject: ["ci": profile]).write(to: file)
    #expect(try connection.profiles()["ci"]?.networkMode == .shared)
    profile[field] = "lab"
    try JSONSerialization.data(withJSONObject: ["ci": profile]).write(to: file)
    #expect(throws: Failure.self) { try connection.profiles() }
}

@Test(arguments: [false, true])
func ec2InventoryUsesOnlySelectedMetadata(network: Bool) async throws {
    let value = await EC2Inventory.collect(network: network) { request in
        #expect(request.url?.host == "169.254.169.254")
        if request.httpMethod == "PUT" {
            #expect(request.url?.path == "/latest/api/token")
            #expect(request.value(forHTTPHeaderField: "X-aws-ec2-metadata-token-ttl-seconds") == "60")
            return "session"
        }
        #expect(request.value(forHTTPHeaderField: "X-aws-ec2-metadata-token") == "session")
        let path = request.url?.path ?? ""
        switch path {
        case "/latest/dynamic/instance-identity/document":
            return #"{"instanceId":"i-test","imageId":"ami-test","accountId":"123","instanceType":"mac2.metal","region":"us-west-2","availabilityZone":"us-west-2a","privateIp":"192.0.2.9"}"#
        case "/latest/meta-data/placement/host-id": return "h-demo"
        default:
            #expect(network)
            #expect(!path.contains("iam") && !path.contains("user-data"))
            if path.hasSuffix("/macs") || path.hasSuffix("/macs/") { return "aa:bb:cc:dd:ee:ff/\n../../invalid" }
            if path.hasSuffix("/vpc-id") { return "vpc-test" }
            return nil
        }
    }
    let cloud = try #require(value)
    #expect(cloud.instance == "i-test")
    #expect(cloud.dedicatedHost == "h-demo")
    #expect(cloud.privateIp == (network ? "192.0.2.9" : ""))
    #expect(cloud.interfaces.map(\.vpc) == (network ? ["vpc-test"] : []))
}

@Test func metadataDeniedDoesNotFallBack() async {
    let result = await EC2Inventory.collect(network: true) { request in
        #expect(request.httpMethod == "PUT")
        return nil
    }
    #expect(result == nil)
    let metrics = InventorySharing().report(cloud: EC2Report())
    #expect(!metrics.hasEc2 && metrics.addresses.isEmpty)
    #expect(metrics.processors > 0 && metrics.memoryBytes > 0)
}

@Test func tunnelRequiresMatchingLocalPolicyAndLiveInstance() async throws {
    let root = try enrollment()
    defer { try? FileManager.default.removeItem(at: root) }
    let service = NetworkPolicy.Service(name: "mcp", transport: .tcp, hostPort: 9080, guestPort: 8443, tunnel: true)
    var profile = ConnectProfile(kind: .launch, source: "base", instance: UUID(), os: "macos", diskGiB: 32)
    profile.networkMode = .restricted
    profile.networkPolicy = NetworkPolicy(name: "agent", allow: [], services: [service])
    var proposal = Spooktacular_Server_V1alpha1_LaunchConfiguration()
    proposal.networkMode = "restricted"
    #expect(throws: ConnectProblem.self) { _ = try profile.network(for: proposal) }
    proposal.networkPolicy = "agent"
    let approved = try profile.network(for: proposal)
    var machine = sample()
    let instance = UUID()
    machine.instanceID = instance
    machine.network = approved
    machine.hostOnlySubnet = machine.subnet
    machine.subnet = nil
    let row = Status(machine: machine, state: "running", networkState: "attached", traffic: .init(listening: ["mcp"]))
    let runtime = ConnectRuntime(root: root, transport: { _,_ in Response(machines: [row]) })
    var journal = ConnectJournal()
    journal.work["job"] = ConnectBinding(name: machine.name, profile: "test", generation: 1, instance: instance,
                                          disposable: true, digest: try profile.digest)
    try JSONEncoder().encode(journal).write(to: root.appendingPathComponent("state.json"))
    let config = root.appendingPathComponent("inventory.json")
    try Data(#"{"network":true}"#.utf8).write(to: config)
    let controller = try ConnectController(runtime: runtime, profiles: ["test": profile])
    try await controller.begin("session")
    var request = ServiceInvitation()
    request.ticket = String(repeating: "a", count: 32)
    request.service = "mcp"
    request.workload = "job"
    request.sessionID = "session"
    request.instance = UUID().uuidString
    await #expect(throws: ConnectProblem.self) { try await controller.reserveService(request) }
    request.instance = instance.uuidString
    #expect(try await controller.reserveService(request) == 9080)
    await #expect(throws: ConnectProblem.self) { try await controller.reserveService(request) }
    await controller.releaseService(request.ticket)
    request.service = "other"
    await #expect(throws: ConnectProblem.self) { try await controller.reserveService(request) }
    await controller.end()
}

@Test func registryProfilesShareOnePullButFenceClonesLocally() async throws {
    let digest = "sha256:" + String(repeating: "a", count: 64)
    let image = "ghcr.io/example/base@" + digest
    let profile = ConnectProfile(kind: .disposable, image: image)
    #expect(profile.validSource)
    #expect(!ConnectProfile(kind: .agent, image: image).validSource)
    #expect(!ConnectProfile(kind: .disposable, image: "ghcr.io/example/base:latest").validSource)
    #expect(!ConnectProfile(kind: .disposable, source: "seed", instance: UUID(), image: image).validSource)
    let id = UUID()
    var calls = 0
    let resolved = try await ServerConnection.materialize(["one": profile, "two": profile]) { ref in
        calls += 1
        return RegistryTemplate(reference: ref.value, digest: digest, template: OCIDigest.templateName(digest),
                                instanceID: id, cached: false)
    }
    #expect(calls == 1)
    for value in resolved.values {
        #expect(value.instance == id)
        #expect(try value.digest == profile.digest)
    }
}
