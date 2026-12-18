import Foundation
import Network
import Testing
@testable import SpookCore

@Suite("Guest readiness")
struct ReadinessTests {
    private func fixture() -> CLI {
        var cli = CLI()
        cli.transport = { _, _ in Response(machines: [Status(machine: sample(), state: "running")]) }
        cli.asyncTransport = { request, _ in
            if request.command == .sshGreeting {
                return Response(greeting: GreetingResponse(hostAlias: sample().hostAlias, address: sample().ip, issue: nil))
            }
            return Response(machines: [Status(machine: sample(), state: "running")])
        }
        cli.output = { _ in }
        return cli
    }

    @Test func readinessKeepsDeadlineAndRejectsIncompatibleReplies() async throws {
        var cli = fixture()
        let deadline = ContinuousClock.now + .seconds(5)
        cli.asyncTransport = { request, budget in
            #expect(request.command == .inspect)
            #expect(request.name == "dev")
            #expect(budget == deadline)
            return Response(machines: [Status(machine: sample(), state: "running")], protocolVersion: 999)
        }
        await #expect(throws: Failure.self) { try await cli.sshTarget("dev", deadline: deadline) }
    }

    @Test func cancelledInventoryReplyNeverReturnsTarget() async throws {
        let job = Task {
            var cli = fixture()
            cli.asyncTransport = { _, _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return Response(machines: [Status(machine: sample(), state: "running")])
            }
            return try await cli.sshTarget("dev", deadline: .now + .seconds(5))
        }
        await #expect(throws: CancellationError.self) { try await job.value }
    }

    @Test func waitRequiresExplicitMatchingGreetingReply() throws {
        let machine = sample()
        let cli = fixture()
        let inventory = Response(machines: [Status(machine: machine, state: "running")])
        #expect(throws: Failure.self) { try cli.greetingIssue(inventory, machine: machine) }
        let wrongIP = GreetingResponse(hostAlias: machine.hostAlias, address: "192.168.65.10", issue: nil)
        #expect(throws: Failure.self) { try cli.greetingIssue(Response(greeting: wrongIP), machine: machine) }
    }

    @Test func disabledRemoteLoginStopsHTTPSBeforeOpenSSH() async throws {
        var cli = fixture()
        cli.asyncTransport = { request, _ in
            #expect(request.command == .inspect)
            var machine = sample()
            machine.account = Account(remoteLogin: false, autoLogin: false, keys: [])
            return Response(machines: [Status(machine: machine, state: "running")])
        }
        cli.guestProbe = { _, _, _ in
            Issue.record("Unexpected login with Remote Login disabled")
            throw Failure("Unexpected SSH")
        }
        await #expect(throws: Failure.self) { try await cli.perform(["wait", "dev", "--https", "example.org"]) }
    }

    @Test func privacyRequiresExplicitDenial() throws {
        #expect(SSHProbeIssue.classify(.posix(.EPERM), reason: nil) == .connection)
        #expect(SSHProbeIssue.classify(.posix(.ENETDOWN), reason: .localNetworkDenied) == .denied)
        #expect(SSHProbeIssue.classify(.posix(.ENETDOWN), reason: nil) == .unreachable)
        #expect(SSHProbeIssue.classify(.posix(.ECONNREFUSED), reason: nil) == .refused)
        var cli = fixture()
        cli.transport = { request, _ in
            if request.command == .sshGreeting {
                let parameters = try #require(request.greeting)
                #expect((1...1000).contains(parameters.milliseconds))
                #expect(parameters.hostAlias == sample().hostAlias)
                return Response(greeting: GreetingResponse(hostAlias: sample().hostAlias, address: sample().ip, issue: .denied))
            }
            return Response(machines: [Status(machine: sample(), state: "running")])
        }
        do {
            try cli.run(["wait", "dev", "--timeout", "1"])
            Issue.record("Missed policy denial")
        } catch {
            #expect(error.localizedDescription.contains("Local Network"))
        }
    }

    @Test(arguments: ["-x.test", "x..test", "a.", "127.0.0.1", "https://example.org", "a.b:80",
                      "x.test/path", "a@b.c", "x.test\n", "a.b;id", "x.'test", String(repeating: "x", count: 64) + ".test"])
    func invalidDestinationsAreLocalUsageErrors(_ host: String) throws {
        var cli = fixture()
        cli.transport = { _, _ in Issue.record("Unexpected XPC"); return Response() }
        do {
            try cli.run(["wait", "dev", "--https", host])
            Issue.record("Accepted unsafe destination")
        } catch let error as Failure { #expect(error.code == 2) }
    }

    @Test func retryOnlyTransientFailures() throws {
        func response(_ code: Int32, _ output: String = "") -> RemoteResult {
            RemoteResult(machine: "dev", exitCode: code, stdout: output)
        }
        for code: Int32 in [5, 6, 7, 28, 52, 55, 56] {
            #expect(try GuestReadiness.retryReason(response(code)) != nil)
        }
        for code: Int32 in [35, 60, 77, 127, 255] {
            #expect(throws: Failure.self) { try GuestReadiness.retryReason(response(code)) }
        }
        #expect(try GuestReadiness.retryReason(response(0, "503")) != nil)
        #expect(try GuestReadiness.retryReason(response(0, "200")) == nil)
        #expect(throws: Failure.self) { try GuestReadiness.retryReason(response(0, "403")) }
        #expect(throws: Failure.self) { try GuestReadiness.retryReason(response(0, "unexpected")) }
    }

    @Test func httpsUsesOnlyTrustedSSHAndRetriesDNS() async throws {
        var cli = fixture()
        var probes = 0
        cli.guestProbe = { machine, command, deadline in
            #expect(Remote.arguments(machine).contains("StrictHostKeyChecking=yes"))
            #expect(Remote.arguments(machine).contains("BatchMode=yes"))
            #expect(command.contains("'https://example.org/'"))
            #expect(command.contains("'--head'"))
            #expect(deadline > .now && deadline <= .now + .seconds(8))
            probes += 1
            return RemoteResult(machine: machine.name, exitCode: probes == 1 ? 6 : 0, stdout: "204")
        }
        try await cli.perform(["wait", "dev", "--https", "example.org", "--timeout", "8"])
        #expect(probes == 2)
    }

    @Test func doctorRedactsAuthenticationFailure() async throws {
        var cli = fixture()
        var json = ""
        cli.output = { json = $0 }
        cli.guestProbe = { _, command, _ in
            #expect(command == "true")
            throw GuestReadiness.sshFailure("Permission denied. sensitive-debug-text")
        }
        do {
            try await cli.perform(["doctor", "--guest", "dev", "--json"])
            Issue.record("Failed login went undetected")
        } catch let error as Failure { #expect(error.code == 3) }
        let checks = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]])
        #expect(checks.suffix(2).first?["ok"] as? Bool == true)
        #expect(checks.last?["ok"] as? Bool == false)
        #expect(json.contains("authentication failed"))
        #expect(!json.contains("sensitive-debug-text"))
    }

    @Test func replacedGuestNeverReceivesProbe() async throws {
        var cli = fixture()
        var counter = 0
        cli.asyncTransport = { _, _ in
            var machine = sample()
            counter += 1
            if counter > 1 { machine.instanceID = UUID() }
            return Response(machines: [Status(machine: machine, state: "running")])
        }
        cli.guestProbe = { _, _, _ in
            Issue.record("Contacted a replacement guest")
            throw Failure("Unexpected SSH")
        }
        await #expect(throws: Failure.self) {
            try await cli.perform(["wait", "dev", "--https", "example.org"])
        }
        #expect(counter == 2)
    }

    @Test func cancelledProbeDoesNotWaitForDeadline() async throws {
        let probe = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await probeSSHAsync("127.0.0.1", until: .now + .seconds(30))
        }
        await #expect(throws: CancellationError.self) { try await probe.value }
    }

    @Test func expiredBudgetNeverStartsRemoteCommand() async throws {
        var cli = fixture()
        cli.guestProbe = { _, _, _ in
            Issue.record("Started an expired probe")
            throw Failure("Unexpected SSH")
        }
        do {
            try await cli.waitForHTTPS(sample(), host: "example.org", deadline: .now)
            Issue.record("Expected timeout")
        } catch let error as Failure { #expect(error.code == 124) }
    }

    @Test func doctorReportsLoginEvenWhenDaemonMissesGreeting() async throws {
        var cli = fixture()
        var json = ""
        cli.output = { json = $0 }
        cli.asyncTransport = { request, _ in
            if request.command == .sshGreeting {
                return Response(greeting: GreetingResponse(hostAlias: sample().hostAlias, address: sample().ip, issue: .greeting))
            }
            return Response(machines: [Status(machine: sample(), state: "running")])
        }
        cli.guestProbe = { machine, command, _ in
            #expect(command == "true")
            return RemoteResult(machine: machine.name, exitCode: 0, stdout: "")
        }
        do {
            try await cli.perform(["doctor", "--guest", "dev", "--json"])
            Issue.record("Missed greeting failure")
        } catch let error as Failure { #expect(error.code == 3) }
        let checks = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]])
        #expect(checks.suffix(2).first?["ok"] as? Bool == false)
        #expect(checks.last?["ok"] as? Bool == true)
        #expect(json.contains("without a valid SSH greeting"))
    }

    @Test func httpsRetriesBootWithoutGreetingPrerequisite() async throws {
        var cli = fixture()
        cli.asyncTransport = { request, _ in
            #expect(request.command == .inspect)
            return Response(machines: [Status(machine: sample(), state: "running")])
        }
        var attempts = 0
        cli.guestProbe = { machine, _, _ in
            attempts += 1
            if attempts == 1 {
                let line = "ssh: connect to host \(machine.ip) port 22: Connection refused\r\n"
                throw try #require(GuestReadiness.connectionDelay(line, machine: machine))
            }
            return RemoteResult(machine: machine.name, exitCode: 0, stdout: "200")
        }
        try await cli.perform(["wait", "dev", "--https", "example.org", "--timeout", "5"])
        #expect(attempts == 2)
    }

    @Test(arguments: ["Host key verification failed", "Permission denied", "unknown error",
                      "ssh: connect to host 192.168.64.11 port 22: Connection refused"])
    func httpsNeverRetriesUnverifiedOrUnknownSSHFailure(_ line: String) async throws {
        var cli = fixture()
        var attempts = 0
        cli.guestProbe = { machine, _, _ in
            attempts += 1
            #expect(GuestReadiness.connectionDelay(line, machine: machine) == nil)
            throw GuestReadiness.sshFailure(line)
        }
        await #expect(throws: Failure.self) {
            try await cli.perform(["wait", "dev", "--https", "example.org", "--timeout", "5"])
        }
        #expect(attempts == 1)
    }
}
