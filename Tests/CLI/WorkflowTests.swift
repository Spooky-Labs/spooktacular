import ArgumentParser
import Foundation
import Testing
@testable import SpookCore

@Suite("CLI workflows", .timeLimit(.minutes(1)))
struct WorkflowTests {
    @Test func suspendWarnsBeforeSendingOnlyForNewSaves() throws {
        var cli = testCLI()
        var order: [String] = []
        cli.diagnostics = { order.append($0) }
        cli.transport = { request, _, _ in order.append(request.command.rawValue); return Response() }
        try cli.run(["suspend", "dev"])
        try cli.run(["suspend", "dev", "--discard"])
        #expect(order.count == 3)
        #expect(order.first?.contains("lose unsaved work") == true)
        #expect(Array(order.dropFirst()) == ["suspend", "discardState"])
    }

    private static func paths(in command: ParsableCommand.Type = Spook.self) -> [String] {
        command.configuration.subcommands.flatMap { child -> [String] in
            let name = child.configuration.commandName ?? ""
            return [name] + paths(in: child).map { name + " " + $0 }
        }
    }

    // Exercise every help path without flooding the executor while XPC tests wait for replies.
    @Test(.serialized, arguments: paths())
    func contextualHelp(_ path: String) throws {
        var cli = testCLI()
        var text = ""
        cli.output = { text = $0 }
        let words = path.components(separatedBy: " ")
        try cli.run(["help"] + words)
        #expect(text.contains("USAGE: spook " + path))
        let first = text
        text = ""
        try cli.run(words + ["--help"])
        #expect(first == text)
    }

    @Test(arguments: ["zsh","bash","fish"])
    func completion(_ shell: String) throws {
        var cli = testCLI()
        var script = ""
        cli.output = { script = $0 }
        try cli.run(["--generate-completion-script",shell])
        #expect(script.contains("spook") && script.contains("snapshot"))
    }

    @Test func configuration() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        var settings = Settings(file: dir.appendingPathComponent("config.json"), environment: [:])
        try settings.change("defaults.memory", "5G", preview: true)
        #expect(try settings.saved().isEmpty)
        try settings.change("defaults.memory", "6G", preview: false)
        try settings.change("profiles.ci.memory", "8G", preview: false)
        #expect(try settings.defaults(profile: "ci")["memory"] == "8G")
        settings.environment = ["SPOOK_MEMORY":"12G"]
        #expect(try settings.defaults(profile: "ci")["memory"] == "12G")
        var cli = testCLI()
        cli.settings = settings
        var memory: UInt64?
        cli.transport = { r, _, _ in memory = r.memory; return Response() }
        cli.output = { _ in }
        try cli.run(["create","example","--profile","ci","--memory","4G"])
        #expect(memory == 4*gib)
        #expect(throws: Failure.self) { try settings.change("defaults.password","secret",preview: false) }
        #expect(throws: Failure.self) { try settings.change("profiles.x.memory","4",preview: false) }
        try settings.change("profiles.ci.memory",nil,preview: false)
        #expect(try settings.profileNames().isEmpty)
    }

    @Test(arguments: [
        ("create dev", "dev"), ("rm dev", "dev"), ("snapshot restore dev label", "label"),
        ("stop dev", "dev"), ("restart dev", "restart dev"), ("image rm example", "example")
    ])
    func offlinePreview(_ command: String, _ target: String) throws {
        var cli = testCLI()
        var output = [String]()
        cli.output = { output.append($0) }
        try cli.run(["--dry-run"] + command.components(separatedBy: " "))
        let preview = try #require(output.last)
        #expect(preview.hasPrefix("Would "))
        #expect(preview.contains(target))
    }

    @Test func suggestsCorrectCommand() throws {
        var cli = testCLI()
        let typo = try #require(throws: Failure.self) { try cli.run(["creat", "dev"]) }
        #expect(typo.localizedDescription.contains("Did you mean 'create'"))
    }

    @Test func dashboardWidthsAndFallback() throws {
        var cli = testCLI()
        cli.colors.stdoutTTY = false
        let rows = [Status(machine: sample(), state: "running"), Status(machine: sample("job"), state: "paused")]
        for width in [8, 24, 80, 160] {
            let frame = cli.dashboardRows(rows, selected: 1, width: width, height: 12, notice: "")
            #expect(!frame.isEmpty)
            #expect(frame.allSatisfy { $0.count < width })
        }
        #expect(cli.dashboardRows([], selected: 0, width: 80, height: 12, notice: "").joined().contains("No VMs"))
        #expect(cli.dashboardRows(rows, selected: 0, width: 80, height: 12, notice: "").first?.contains("2/2") == true)
    }

    @Test(arguments: ["logs dev --since 1h", "events --once", "stats", "top", "ps", "info"])
    func machineReadableStreams(_ command: String) async throws {
        var cli = testCLI()
        var lines = [String]()
        cli.output = { lines.append($0) }
        let event = VMEvent(machine: "dev", action: "run", outcome: "completed")
        let response = Response(message: "fixture service", machines: [Status(machine: sample(), state: "running")], events: [event])
        cli.transport = { _, _, _ in response }
        cli.asyncTransport = { _, _ in response }
        try await cli.perform(["--json"] + command.components(separatedBy: " "))

        try #require(lines.count == 1)
        let line = lines[0]
        #expect(!line.contains("\n") && !line.contains("\u{1b}"))
        let data = Data(line.utf8)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        switch command {
        case "top", "ps":
            let rows = try decoder.decode([Status].self, from: data)
            #expect(rows.map(\.machine.name) == ["dev"])
            #expect(rows.map(\.state) == ["running"])
        case "stats":
            let stats = try decoder.decode(Sample.self, from: data)
            #expect(stats.guests.map(\.name) == ["dev"])
            #expect(stats.guests.first?.virtualCPUs == 2)
            #expect(stats.guests.first?.assignedBytes == 4 * gib)
        case "info":
            let host = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(host["service"] as? String == "fixture service")
        default:
            let logged = try decoder.decode(VMEvent.self, from: data)
            #expect(logged.id == event.id)
        }
    }

    @Test func journalDuration() throws {
        #expect(throws: Failure.self) { try CLI.duration("0d") }
        #expect(try CLI.duration("2h") == 7200)
    }

    @Test func progressWithAndWithoutTotal() {
        let sample = JobProgress(stage: "Downloading", completed: 1024, total: 2048, bytesPerSecond: 1024)
        #expect(ProgressRenderer.describe(sample, elapsed: 1).contains("50%"))
        #expect(!ProgressRenderer.describe(nil, elapsed: 5).contains("%"))
    }

    @Test func cancelledRefreshSkipsFirstSample() async {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            for await _ in testCLI().ticks(every: 120) { return false }
            return true
        }
        #expect(await task.value)
    }

    @Test func cancelsRefresh() async throws {
        let clock = ContinuousClock()
        // Wait for the first sample before measuring cancellation. A busy
        // test runner can delay initial scheduling by several seconds.
        let (started, signal) = AsyncStream.makeStream(of: Void.self)
        let task = Task {
            var completed = 0
            defer { signal.finish() }
            for await _ in testCLI().ticks(every: 120) {
                completed += 1
                signal.yield(())
            }
            return completed
        }
        for await _ in started { break }
        let start = clock.now
        task.cancel()
        #expect(await task.value == 1)
        #expect(start.duration(to: clock.now) < .seconds(2))
    }

    @Test func quietAndVerboseDiagnostics() async throws {
        var cli = testCLI()
        var lines = [String]()
        var diagnostic = [String]()
        cli.output = { lines.append($0) }
        cli.diagnostics = { diagnostic.append($0) }
        cli.transport = { _, _, _ in Response(message: "ok") }
        try await cli.perform(["--quiet", "pause", "dev"])
        #expect(lines.isEmpty && diagnostic.isEmpty)
        try await cli.perform(["--verbose", "ps", "--json"])
        #expect(lines == ["[]"])
        #expect(diagnostic.count == 1 && diagnostic[0].contains("ps"))
        #expect(throws: Failure.self) { try cli.run(["--quiet", "--verbose", "ps"]) }
    }

    @Test func hostMTUIsInformational() throws {
        let standard = Check.uplink(interface: "en1", mtu: 1500)
        #expect(standard.ok && standard.advisory == nil)
        #expect(standard.summary.contains("en1 1500"))
        let jumbo = Check.uplink(interface: "en9", mtu: 9001)
        #expect(jumbo.ok && jumbo.advisory == nil)
        #expect(jumbo.summary == "Host IPv4 MTU (en9 9001)")
        let data = try JSONEncoder().encode(jumbo)
        let fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(fields["mtu"] as? Int == 9001)
        #expect(fields["interface"] as? String == "en9")
        #expect(fields["advisory"] == nil)
        let offline = Check.uplink(interface: nil, mtu: nil)
        #expect(offline.ok && offline.advisory != nil && offline.mtu == nil)
    }

    @Test("Doctor preserves the failing check and its remedy in JSON", arguments: [
        (false, "Signed XPC", "Check spook service status as the registered operator."),
        (true, "Dedicated storage read access", "Access denied to spookd")
    ])
    func doctorFailure(storage: Bool, label: String, remedy: String) throws {
        struct Diagnostic: Decodable {
            let name: String
            let ok: Bool
            let remedy: String
        }
        var cli = testCLI()
        var output = [String]()
        var calls = [Request.Command]()
        cli.output = { output.append($0) }
        cli.transport = { request, _, _ in
            calls.append(request.command)
            guard storage else { throw Failure("not installed") }
            if request.command == .storageCheck {
                #expect(request.storageMount == "/Volumes/One")
                throw Failure("Access denied to spookd")
            }
            return Response()
        }
        let error = try #require(throws: Failure.self) {
            try cli.run(["doctor", "--json"] + (storage ? ["--storage", "/Volumes/One"] : []))
        }
        #expect(error.code == 3)
        #expect(calls == (storage ? [.info, .storageCheck] : [.info]))
        try #require(output.count == 1)
        let checks = try JSONDecoder().decode([Diagnostic].self, from: Data(output[0].utf8))
        #expect(checks.contains { $0.name == "Host IPv4 MTU" })
        let failed = try #require(checks.first { $0.name == label })
        #expect(!failed.ok)
        #expect(failed.remedy == remedy)
    }

    @Test("Only explicit upgrade checks fail on a busy or older service", arguments: [
        (Optional<[String]>.none, false), ([], true), (["Shut down dev (running)."], false)
    ])
    func upgradePreview(blockers: [String]?, ready: Bool) throws {
        var cli = testCLI()
        cli.transport = { request, _, _ in
            #expect(request.command == .info)
            return Response(upgradeBlockers: blockers)
        }
        let normal = try cli.hostChecks(storage: nil, upgrade: false)
        #expect(!normal.contains { $0.name == "Upgrade readiness" })
        let checks = try cli.hostChecks(storage: nil, upgrade: true)
        let check = try #require(checks.first { $0.name == "Upgrade readiness" })
        #expect(check.ok == ready)
        if !ready {
            #expect(check.remedy.contains(blockers?.first ?? "matching CLI"))
            let failure = try #require(throws: Failure.self) { try cli.reportChecks([check]) }
            #expect(failure.code == 3)
        }
    }

    @Test("A verified folder still requires a successful daemon listing", arguments: [true, false])
    func storageListing(readable: Bool) throws {
        let report = StorageInspection(serviceUID: 502, expectedVolume: nil, mountedVolume: "new",
                                       directoryVerified: true, readable: readable,
                                       failure: readable ? nil : "Access denied to spookd")
        let checks = Check.storage(report, path: "/Volumes/New")
        try #require(checks.count == 4)
        #expect(checks.dropLast().allSatisfy { $0.ok })
        #expect(checks[1].summary.contains("no registration"))
        #expect(checks[2].summary.contains("UID 502"))
        let listing = try #require(checks.last)
        #expect(listing.name == "Dedicated storage read access")
        #expect(listing.ok == readable)
        #expect(listing.remedy == (readable ? "" : "Access denied to spookd"))
    }

    @Test func diagnosticStopsAtFirstFailedStage() throws {
        var cli = testCLI()
        var output = ""
        cli.output = { output = $0 }
        cli.transport = { request, _, _ in
            if request.command == .info { return Response(upgradeBlockers: []) }
            #expect(request.detailedStorage == true)
            let report = StorageInspection(serviceUID: 502, expectedVolume: "original",
                                           mountedVolume: "other", failure: "Remount the original volume.")
            return Response(storageInspection: report)
        }
        let failure = try #require(throws: Failure.self) {
            try cli.run(["doctor", "--upgrade", "--storage", "/Volumes/One", "--json"])
        }
        #expect(failure.code == 3)
        let rows = try #require(JSONSerialization.jsonObject(with: Data(output.utf8)) as? [[String: Any]])
        #expect(rows.suffix(3).compactMap { $0["name"] as? String } == ["Upgrade readiness", "Dedicated APFS mount", "Volume identity"])
        #expect(rows.last?["ok"] as? Bool == false)
        #expect(rows.last?["detail"] as? String == "other, expected original")
        #expect(rows.last?["remedy"] as? String == "Remount the original volume.")
    }

    @Test func journalFollowDeduplicatesEntries() async throws {
        var cli = testCLI()
        var output = [String]()
        let event = VMEvent(machine: "dev", action: "run", outcome: "completed")
        let next = VMEvent(machine: "dev", action: "runtime", outcome: "stopped")
        var calls = 0
        cli.output = { output.append($0) }
        cli.asyncTransport = { request, _ in
            #expect(request.command == .events)
            calls += 1
            switch calls {
            case 1: return Response(events: [event])
            case 2: return Response(events: [event, next])
            default: throw CancellationError()
            }
        }
        await #expect(throws: CancellationError.self) {
            try await cli.perform(["logs", "dev", "--follow", "--json"])
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let events = try output.map { try decoder.decode(VMEvent.self, from: Data($0.utf8)) }
        #expect(events.map(\.id) == [event.id, next.id])
    }

}

extension WorkflowTests {
    @Test("Guarded operations opt into UUID checks on the wire", arguments: ["create", "run", "stop", "rm"])
    func jobIdentity(_ action: String) throws {
        let id = UUID()
        var cli = testCLI()
        var sent = [Request]()
        cli.transport = { request, _, _ in
            if request.command == .inspect { return Response(machines: [Status(machine: sample(), state: "stopped")]) }
            sent.append(request)
            return Response(message: "OK")
        }
        var args = [action, "dev"]
        if action == "create" { args += ["--from", "seed", "--if-source-instance", id.uuidString] }
        else { args += ["--if-instance", id.uuidString] }
        if action == "stop" { args.append("--force") }
        if action == "rm" { args.append("--yes") }
        try cli.run(args)
        #expect(sent.count == 1)
        #expect(sent.first?.expectedInstance == id)
        #expect(sent.first?.protocolVersion == guardedRequestVersion)
    }
}
