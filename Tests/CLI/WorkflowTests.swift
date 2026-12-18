import ArgumentParser
import Foundation
import Testing
@testable import SpookCore

@Suite("CLI workflows", .timeLimit(.minutes(1)))
struct WorkflowTests {
    private static func paths(in command: ParsableCommand.Type = Spook.self) -> [String] {
        command.configuration.subcommands.flatMap { child -> [String] in
            let name = child.configuration.commandName ?? ""
            return [name] + paths(in: child).map { name + " " + $0 }
        }
    }

    @Test(arguments: paths())
    func contextualHelp(_ path: String) throws {
        var cli = testCLI()
        var text = ""
        cli.output = { text = $0 }
        cli.transport = { _,_ in Issue.record("Help contacted daemon"); throw Failure("offline") }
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
        cli.transport = { r,_ in memory = r.memory; return Response() }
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
        ("stop dev", "dev"), ("image rm example", "example")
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
        cli.transport = { _, _ in response }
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

    @Test(arguments: [0.0, 19.6, 100.0])
    func parsesResourceCounters(_ cpu: Double) throws {
        let usage = try Usage(line: "\(cpu) 2048 8192 128 321\n")
        #expect(usage.cpuPercent == cpu)
        #expect(usage.memoryUsedBytes == 2048)
        #expect(usage.diskUsedBytes == 8192)
        #expect(usage.receivedBytes == 128)
        #expect(usage.sentBytes == 321)
    }

    @Test(arguments: [
        "nan 1 2 3 4", "inf 1 2 3 4", "-1 1 2 3 4", "100.1 1 2 3 4",
        "0 1 2 -1 4", "0 1 2 3 18446744073709551616", "0 1 2 3", "0 1 2 3 4 5"
    ])
    func rejectsInvalidCounters(_ line: String) {
        #expect(throws: Failure.self) { try Usage(line: line) }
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

    @Test func diagnosticStreamsAndSafety() async throws {
        var cli = testCLI()
        var lines = [String]()
        var diagnostic = [String]()
        cli.output = { lines.append($0) }
        cli.diagnostics = { diagnostic.append($0) }
        cli.transport = { _,_ in Response(message: "ok") }
        try await cli.perform(["--quiet", "pause", "dev"])
        #expect(lines.isEmpty && diagnostic.isEmpty)
        try await cli.perform(["--verbose", "ps", "--json"])
        #expect(lines == ["[]"])
        #expect(diagnostic.count == 1 && diagnostic[0].contains("ps"))
        #expect(throws: Failure.self) { try cli.run(["--quiet", "--verbose", "ps"]) }
        #expect(throws: Failure.self) { try cli.run(["--json", "ssh", "dev"]) }
        #expect(throws: Failure.self) { try cli.run(["--no-input", "stop", "dev", "--ssh"]) }
        #expect(throws: Failure.self) { try cli.run(["--dry-run", "exec", "dev", "--", "true"]) }
        cli.transport = { _,_ in Response(protocolVersion: 999) }
        #expect(throws: Failure.self) { try cli.run(["ps"]) }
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

    @Test func doctorReportsOffline() throws {
        var cli = testCLI()
        var text = ""
        cli.output = { text = $0 }
        cli.transport = { _,_ in throw Failure("not installed") }
        do { try cli.run(["doctor","--json"]); Issue.record("Doctor missed offline service") }
        catch let error as Failure { #expect(error.code == 3) }
        let checks = try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [[String:Any]])
        #expect(checks.contains { $0["name"] as? String == "Host IPv4 MTU" })
        #expect(checks.contains { $0["name"] as? String == "Signed XPC" && $0["ok"] as? Bool == false })
    }

    @Test func copyPreviewAndEndpointValidation() async throws {
        var cli = testCLI()
        var output = [String]()
        var requests = [Request]()
        cli.output = { output.append($0) }
        cli.asyncTransport = { request, _ in
            requests.append(request)
            guard request.command == .inspect else { return Response() }
            return Response(machines: [Status(machine: sample(request.name), state: "running")])
        }
        try await cli.perform(["cp", "./test dir", "dev:/tmp", "--dry-run"])
        try await cli.perform(["cp", "dev:/tmp/output", "./results", "--dry-run", "--json"])
        #expect(requests.map(\.name) == ["dev", "dev"])
        #expect(output.first?.contains("Would copy") == true)
        #expect(output.last?.contains("\"message\"") == true)
        for args in [["cp", "a", "b"], ["cp", "dev:/a", "ci:/b"]] {
            let failure = try await #require(throws: Failure.self) { try await cli.perform(args) }
            #expect(failure.code == 2)
        }
        #expect(requests.map(\.command) == [.inspect, .inspect])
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

    @Test(.tags(.guestSSH)) func sshReadiness() {
        var greeting = SSHGreeting()
        let empty = greeting.consume(Data())
        #expect(!empty)
        let partial = greeting.consume(Data("Starting service\r\nSSH-2".utf8))
        #expect(!partial)
        let unterminated = greeting.consume(Data(".0-OpenSSH_10.0\r".utf8))
        #expect(!unterminated)
        #expect(!greeting.ready)
        let complete = greeting.consume(Data("\n".utf8))
        #expect(complete)
        #expect(greeting.ready)
        for bad in ["SSH-2.0-\r\n", "SSH-1.5-Old\n", String(repeating: "x", count: 8193)] {
            var invalid = SSHGreeting()
            let rejected = invalid.consume(Data(bad.utf8))
            #expect(rejected)
            #expect(!invalid.ready)
        }
    }

    @Test func subprocess() async throws {
        #expect(Remote.shell(["echo","it's"]) == "'echo' 'it'\\''s'")
        #expect(Remote.endpoint("dev:/tmp/a b")?.path == "/tmp/a b")
        #expect(Remote.endpoint("/tmp/foo") == nil)
        let result = try await Remote.run(sample(), executable: "/bin/sh", args: ["-c","printf okay; exit 7"],timeout: 5,output: .json)
        #expect(result.stdout == "okay" && result.exitCode == 7)
        do {
            _ = try await Remote.run(sample(), executable: "/bin/sleep", args: ["30"],timeout: 1,output: .terminal)
            Issue.record("Missing timeout")
        } catch let error as Failure { #expect(error.code == 124) }
    }
}
