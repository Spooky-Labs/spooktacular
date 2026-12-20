import Foundation
import Network
import Testing
@testable import SpookCore

// These deadline tests launch real SSH stand-ins. Keep those processes from competing
// for the same short budgets while the independent CLI and daemon suites run in parallel.
@Suite("Guest readiness", .serialized, .tags(.guestSSH), .timeLimit(.minutes(1)))
struct ReadinessTests {
    private func fixture() -> CLI {
        var cli = testCLI()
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
        let boot = UUID()
        var cli = fixture()
        cli.localGreeting = { ip, _ in
            #expect(ip == sample().ip)
            throw SSHProbeIssue.denied
        }
        cli.transport = { request, _ in
            if request.command == .sshGreeting {
                let parameters = try #require(request.greeting)
                #expect((1...1000).contains(parameters.milliseconds))
                #expect(parameters.hostAlias == sample().hostAlias)
                return Response(greeting: GreetingResponse(hostAlias: sample().hostAlias, address: sample().ip, issue: .denied), bootID: boot)
            }
            return Response(machines: [Status(machine: sample(), state: "running")])
        }
        do {
            try cli.run(["wait", "dev", "--timeout", "1"])
            Issue.record("Missed policy denial")
        } catch {
            #expect(error.localizedDescription == SSHProbeIssue.bothDenied)
        }
    }

    @Test(arguments: [["wait", "dev"], ["run", "dev", "--wait"], ["restart", "dev", "--wait"],
                      ["provision", "dev", "--rotate-host-keys", "--password-stdin"]])
    func operatorGreetingAfterServiceDenial(_ arguments: [String]) throws {
        var cli = fixture()
        var vm = sample()
        vm.templateInstanceID = UUID()
        let boot = UUID()
        var events = [String]()
        var state = arguments.first == "run" ? "stopped" : "running"
        cli.transport = { request, _ in
            if request.command == .sshGreeting {
                #expect(request.password == nil && request.name == vm.name)
                events.append("daemon")
                return Response(greeting: GreetingResponse(hostAlias: vm.hostAlias, address: vm.ip, issue: .denied), bootID: boot)
            }
            if request.command == .stop { state = "stopped" }
            if request.command == .run { state = "running" }
            if request.command == .inspect && events.last == "operator" { events.append("verified") }
            return Response(machines: [Status(machine: vm, state: state)], bootID: boot)
        }
        cli.localGreeting = { ip, deadline in
            #expect(ip == vm.ip && deadline > .now())
            #expect(deadline <= DispatchTime.now() + 10)
            events.append("operator")
        }
        cli.readPassword = { _ in events.append("prompt"); return "fixture" }
        cli.rotateKeys = { _, _ in events.append("rotate") }
        try cli.run(arguments)
        let rotation = arguments.first == "provision" ? ["prompt", "rotate"] : []
        #expect(events == ["daemon", "operator", "verified"] + rotation)
    }

    @Test(arguments: ["restart", "replacement", "paused", "wrong-address", "old-service"])
    func fallbackRejectsStaleOrIncompleteIdentity(_ scenario: String) throws {
        var cli = fixture()
        let boot = UUID()
        let vm = sample()
        var probed = false
        cli.transport = { request, _ in
            if request.command == .sshGreeting {
                let address = scenario == "wrong-address" ? "192.168.65.10" : vm.ip
                return Response(greeting: GreetingResponse(hostAlias: vm.hostAlias, address: address, issue: .denied),
                                bootID: scenario == "old-service" ? nil : boot)
            }
            var current = vm
            if scenario == "replacement" && probed { current.instanceID = UUID() }
            let state = scenario == "paused" && probed ? "paused" : "running"
            return Response(machines: [Status(machine: current, state: state)],
                            bootID: scenario == "restart" && probed ? UUID() : boot)
        }
        cli.localGreeting = { _, _ in probed = true }
        #expect(throws: Failure.self) { try cli.run(["wait", "dev", "--timeout", "1"]) }
        #expect(probed == !["wrong-address", "old-service"].contains(scenario))
    }

    @Test(arguments: [true, false])
    func doctorDistinguishesOperatorAccessFromLogin(_ allowed: Bool) async throws {
        var cli = fixture()
        let boot = UUID()
        var json = ""
        cli.output = { json = $0 }
        cli.asyncTransport = { request, _ in
            if request.command == .sshGreeting {
                let denial = GreetingResponse(hostAlias: sample().hostAlias, address: sample().ip, issue: .denied)
                return Response(greeting: denial, bootID: boot)
            }
            return Response(machines: [Status(machine: sample(), state: "running")], bootID: boot)
        }
        cli.localGreetingAsync = { ip, deadline in
            #expect(ip == sample().ip && deadline <= ContinuousClock.now + .seconds(10))
            if !allowed { throw SSHProbeIssue.denied }
        }
        cli.guestProbe = { machine, command, _ in
            #expect(command == "true")
            return RemoteResult(machine: machine.name, exitCode: 0, stdout: "")
        }
        do {
            cli.asJSON = true
            try await cli.diagnoseGuest("dev", hostChecks: [])
            #expect(allowed)
        } catch let error as Failure {
            #expect(!allowed && error.code == 3)
        }
        let checks = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]])
        let greeting = try #require(checks.first { $0["name"] as? String == "Guest SSH greeting" })
        #expect(greeting["ok"] as? Bool == allowed)
        let hint = try #require(greeting[allowed ? "advisory" : "remedy"] as? String)
        #expect(hint.contains("Local Network"))
        let login = try #require(checks.first { $0["name"] as? String == "Guest batch SSH login" })
        #expect(login["ok"] as? Bool == true)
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

    @Test(arguments: ["200", "204", "299", "301", "399\n"])
    func acceptsSuccessAndRedirects(_ status: String) throws {
        let result = RemoteResult(machine: "dev", exitCode: 0, stdout: status)
        #expect(try GuestReadiness.retryReason(result) == nil)
    }

    @Test(arguments: [408, 429, 500, 502, 503, 504])
    func retriesTransientHTTP(_ status: Int) throws {
        let result = RemoteResult(machine: "dev", exitCode: 0, stdout: String(status))
        #expect(try GuestReadiness.retryReason(result) == "HTTP \(status)")
    }

    @Test(arguments: ["199", "400", "403", "404", "501", "unexpected", "2000", ""])
    func rejectsPermanentOrMalformedHTTP(_ status: String) {
        let result = RemoteResult(machine: "dev", exitCode: 0, stdout: status)
        #expect(throws: Failure.self) { try GuestReadiness.retryReason(result) }
    }

    @Test(arguments: [(5, "DNS"), (6, "DNS"), (7, "TCP"), (28, "timed out"),
                      (52, "interrupted"), (55, "interrupted"), (56, "interrupted")])
    func retriesTransientTransport(_ code: Int, _ reason: String) throws {
        let result = RemoteResult(machine: "dev", exitCode: Int32(code), stdout: "")
        let retry = try #require(try GuestReadiness.retryReason(result))
        #expect(retry.contains(reason))
    }

    @Test(arguments: [(35, "TLS"), (51, "TLS"), (60, "TLS"), (77, "TLS"), (127, "status 127"), (255, "SSH")])
    func rejectsPermanentTransportFailure(_ code: Int, _ diagnostic: String) throws {
        let result = RemoteResult(machine: "dev", exitCode: Int32(code), stdout: "")
        let failure = try #require(throws: Failure.self) { try GuestReadiness.retryReason(result) }
        #expect(failure.localizedDescription.contains(diagnostic))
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
        let greeting = try #require(checks.first { $0["name"] as? String == "Guest SSH greeting" })
        let login = try #require(checks.first { $0["name"] as? String == "Guest batch SSH login" })
        #expect(greeting["ok"] as? Bool == true)
        #expect(login["ok"] as? Bool == false)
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
        let greeting = try #require(checks.first { $0["name"] as? String == "Guest SSH greeting" })
        let login = try #require(checks.first { $0["name"] as? String == "Guest batch SSH login" })
        #expect(greeting["ok"] as? Bool == false)
        #expect(login["ok"] as? Bool == true)
        #expect(json.contains("without a valid SSH greeting"))
    }

    // Feed stderr and exit status through the same subprocess path as OpenSSH.
    private static func failedSSH(_ machine: Machine, _ line: String, until deadline: ContinuousClock.Instant) async throws -> RemoteResult {
        try await Remote.run(machine, executable: "/bin/sh",
                             args: ["-c", #"printf '%s\n' "$1" >&2; exit 255"#, "fixture", line],
                             timeout: nil, output: .probe(deadline))
    }

    private func provisioned(_ boot: UUID) -> CLI {
        var cli = testCLI()
        cli.output = { _ in }
        cli.asyncTransport = { request, _ in
            #expect(request.command == .inspect && request.name == "dev")
            return Response(machines: [Status(machine: sample(), state: "running")], bootID: boot)
        }
        return cli
    }

    @Test(arguments: ["run", "restart", "wait"])
    func verifiedLoginUsesFreshSSHAndNoGreeting(_ verb: String) async throws {
        let boot = UUID()
        var cli = provisioned(boot)
        var actions: [Request.Command] = []
        var output = [String]()
        cli.output = { output.append($0) }
        cli.transport = { request, _ in
            actions.append(request.command)
            let state = verb == "restart" && request.command == .inspect ? "running" : "stopped"
            return Response(machines: [Status(machine: sample(), state: state)], bootID: boot)
        }
        cli.guestProbe = { machine, command, deadline in
            #expect(command == "true")
            #expect(deadline > .now && deadline <= .now + .seconds(5))
            let args = Remote.sshArguments(machine, command: command, output: .probe(deadline))
            #expect(args.contains("HostKeyAlias=\(machine.hostAlias)"))
            #expect(args.contains("BatchMode=yes") && args.contains("StrictHostKeyChecking=yes"))
            #expect(args.contains("UpdateHostKeys=no") && args.contains("ClearAllForwardings=yes"))
            #expect(args.contains("-S") && args.contains("none"))
            #expect(args.suffix(3) == ["-T", "\(machine.user)@\(machine.ip)", "true"])
            return RemoteResult(machine: machine.name, exitCode: 0, stdout: "")
        }
        try await cli.perform([verb, "dev", verb == "wait" ? "--authenticated" : "--wait-authenticated",
                               "--json", "--timeout", "5"])
        let expected: [Request.Command] = verb == "wait" ? [] : (verb == "run" ? [.inspect, .run] : [.inspect, .stop, .ps, .run])
        #expect(actions == expected)
        #expect(output.count == 1)
        let data = try #require(output.first).data(using: .utf8)
        let result = try JSONDecoder().decode([String: String].self, from: #require(data))
        #expect(result["message"]?.contains("Verified batch SSH login") == true)
    }

    @Test(arguments: [["wait", "dev", "--authenticated", "--https", "example.org"],
                      ["run", "dev", "--wait", "--wait-authenticated"],
                      ["restart", "dev", "--wait", "--wait-authenticated"],
                      ["run", "dev", "--wait-authenticated", "--password-stdin"],
                      ["run", "dev", "--wait-authenticated", "--ssh-key", "unused"]])
    func incompatibleLoginModesNeverStart(_ arguments: [String]) throws {
        var cli = testCLI()
        let failure = try #require(throws: Failure.self) { try cli.run(arguments) }
        #expect(failure.code == 2)
    }

    @Test(arguments: [true, false])
    func loginRejectsFirstBootAndDisabledSSHBeforeRestart(_ firstBoot: Bool) throws {
        var cli = testCLI()
        cli.transport = { request, _ in
            #expect(request.command == .inspect)
            var vm = sample(firstBoot: firstBoot)
            vm.account = Account(remoteLogin: firstBoot, autoLogin: false, keys: [])
            return Response(machines: [Status(machine: vm, state: "running")])
        }
        let failure = try #require(throws: Failure.self) { try cli.run(["restart", "dev", "--wait-authenticated"]) }
        #expect(failure.localizedDescription.contains(firstBoot ? "first boot" : "Remote Login"))
    }

    @Test(arguments: ["new-boot", "new-vm", "missing-boot", "stopped", "new-address"])
    func authenticatedResultRequiresSameRunningBoot(_ change: String) async throws {
        var cli = testCLI()
        let boot = UUID()
        var probed = false
        cli.asyncTransport = { request, _ in
            #expect(request.command == .inspect)
            var vm = sample()
            if probed && change == "new-vm" { vm.instanceID = UUID() }
            if probed && change == "new-address" { vm = sample(subnet: "192.168.65") }
            let state = probed && change == "stopped" ? "stopped" : "running"
            let id = change == "missing-boot" ? nil : (probed && change == "new-boot" ? UUID() : boot)
            return Response(machines: [Status(machine: vm, state: state)], bootID: id)
        }
        cli.guestProbe = { machine, _, _ in
            probed = true
            return RemoteResult(machine: machine.name, exitCode: 0, stdout: nil)
        }
        await #expect(throws: Failure.self) { try await cli.perform(["wait", "dev", "--authenticated"]) }
        #expect(probed == (change != "missing-boot"))
    }

    @Test func loginRejectsRestartBeforeFirstProbeAndSkipsSetup() async throws {
        let script = try temporaryFile("true")
        defer { try? FileManager.default.removeItem(at: script) }
        var cli = provisioned(UUID())
        cli.transport = { _, _ in Response(machines: [Status(machine: sample(), state: "stopped")], bootID: UUID()) }
        let error = try await #require(throws: Failure.self) {
            try await cli.perform(["run", "dev", "--wait-authenticated", "--setup", script.path])
        }
        #expect(error.localizedDescription.contains("Started dev"))
        #expect(error.localizedDescription.contains("stopped or changed"))
        #expect(error.localizedDescription.contains("spook ps -a"))
    }

    @Test func authenticatedWaitRetriesOnlyConnectionFailures() async throws {
        var cli = provisioned(UUID())
        var attempts = 0
        cli.guestProbe = { machine, _, deadline in
            attempts += 1
            if attempts == 1 {
                return try await Self.failedSSH(machine, "ssh: connect to host \(machine.ip) port 22: Connection refused", until: deadline)
            }
            return RemoteResult(machine: machine.name, exitCode: 0, stdout: nil)
        }
        try await cli.perform(["wait", "dev", "--authenticated", "--timeout", "5"])
        #expect(attempts == 2)
    }

    @Test(arguments: ["Permission denied.", "Host key verification failed.", "Unknown SSH failure"])
    func authenticatedLoginStopsOnPermanentFailure(_ line: String) async throws {
        var cli = provisioned(UUID())
        var attempts = 0
        cli.guestProbe = { machine, _, deadline in
            attempts += 1
            return try await Self.failedSSH(machine, line + "\nprivate-detail", until: deadline)
        }
        let failure = try await #require(throws: Failure.self) { try await cli.perform(["wait", "dev", "--authenticated"]) }
        #expect(failure.code == 1)
        #expect(!failure.localizedDescription.contains("private-detail"))
        #expect(attempts == 1)
    }

    @Test func authenticatedDeadlineIncludesBackoff() async throws {
        var cli = provisioned(UUID())
        var attempts = 0
        cli.guestProbe = { _, _, _ in
            attempts += 1
            throw GuestReadiness.Connecting(reason: "connection refused")
        }
        let failure = try await #require(throws: Failure.self) {
            try await cli.waitForLogin("dev", deadline: .now + .milliseconds(150))
        }
        #expect(failure.code == 124 && attempts == 1)
    }

    @Test func authenticatedCancellationStopsBeforeRetry() async throws {
        var cli = provisioned(UUID())
        cli.guestProbe = { _, _, _ in
            withUnsafeCurrentTask { $0?.cancel() }
            throw GuestReadiness.Connecting(reason: "connection refused")
        }
        let task = Task { try await cli.perform(["wait", "dev", "--authenticated"]) }
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func httpsRetriesBootWithoutGreetingPrerequisite() async throws {
        var cli = fixture()
        cli.asyncTransport = { request, _ in
            #expect(request.command == .inspect)
            return Response(machines: [Status(machine: sample(), state: "running")])
        }
        var attempts = 0
        cli.guestProbe = { machine, _, deadline in
            attempts += 1
            if attempts == 1 {
                let line = "ssh: connect to host \(machine.ip) port 22: Connection refused\r\n"
                return try await Self.failedSSH(machine, line, until: deadline)
            }
            return RemoteResult(machine: machine.name, exitCode: 0, stdout: "200")
        }
        try await cli.perform(["wait", "dev", "--https", "example.org", "--timeout", "5"])
        #expect(attempts == 2)
    }

    @Test(arguments: [
        ("Host key verification failed.", "host key verification failed"),
        ("REMOTE HOST IDENTIFICATION HAS CHANGED!", "host key verification failed"),
        ("Permission denied.", "authentication failed"),
        ("unknown error", "Batch SSH failed"),
        ("ssh: connect to host 192.168.64.11 port 22: Connection refused", "Batch SSH failed")
    ])
    func httpsNeverRetriesUnverifiedOrUnknownSSHFailure(_ line: String, _ diagnostic: String) async throws {
        try await confirmation("One SSH attempt") { attempted in
            var cli = fixture()
            cli.guestProbe = { machine, _, deadline in
                attempted()
                let stderr = line.hasPrefix("ssh:") ? line : line + "\nsensitive-debug-text"
                return try await Self.failedSSH(machine, stderr, until: deadline)
            }
            let error = try await #require(throws: Failure.self) {
                try await cli.perform(["wait", "dev", "--https", "example.org", "--timeout", "5"])
            }
            #expect(error.localizedDescription.contains(diagnostic))
            #expect(!error.localizedDescription.contains("sensitive-debug-text"))
        }
    }
}
