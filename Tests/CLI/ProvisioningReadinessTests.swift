import Foundation
import Testing
@testable import SpookCore

@Suite("Unattended key provisioning", .tags(.guestSSH), .timeLimit(.minutes(1)))
struct ProvisioningReadinessTests {
    @Test(arguments: ["first boot", "saved keys", "rotation"])
    func doubleDenial(_ operation: String) throws {
        var cli = testCLI()
        let first = operation == "first boot"
        var vm = sample(firstBoot: first)
        vm.account = Account(remoteLogin: true, autoLogin: false, keys: ["public"])
        if operation == "rotation" { vm.templateInstanceID = UUID() }
        let boot = UUID()
        var running = !first
        var steps = [String]()
        cli.transport = { request, _ in
            if request.command == .run { running = true }
            if request.command == .sshGreeting {
                #expect(request.password == nil)
                steps.append("daemon")
                return Response(greeting: GreetingResponse(hostAlias: vm.hostAlias, address: vm.ip, issue: .denied), bootID: boot)
            }
            return Response(machines: [Status(machine: vm, state: running ? "running" : "stopped")], bootID: boot)
        }
        cli.localGreeting = { _, _ in steps.append("operator"); throw SSHProbeIssue.denied }
        cli.provisioningExchange = { address, deadline in
            #expect(address == vm.ip)
            #expect(deadline > .now() && deadline <= DispatchTime.now() + 6)
            steps.append("exchange")
            return true
        }
        cli.readPassword = { piped in
            #expect(piped)
            steps.append("prompt")
            return "fixture"
        }
        cli.authorize = { guest, keys, _ in
            #expect(guest.hostAlias == vm.hostAlias && keys == ["public"])
            steps.append("install")
        }
        cli.rotateKeys = { _, _ in steps.append("rotate") }
        cli.output = { _ in }
        let flags = operation == "rotation" ? ["--rotate-host-keys"] : []
        try cli.run([first ? "run" : "provision", "dev", "--password-stdin", "--no-input"] + flags)
        let checks = ["daemon", "operator", "exchange"]
        #expect(steps == (first ? ["prompt"] + checks + ["install"] :
                           checks + ["prompt", operation == "rotation" ? "rotate" : "install"]))
    }

    @Test(arguments: ["before", "during", "prompt", "missing boot", "disabled", "unavailable"])
    func failClosed(_ stage: String) throws {
        var cli = testCLI()
        var vm = sample()
        vm.templateInstanceID = UUID()
        let original = UUID()
        var boot = original
        var checked = false
        var prompted = false
        cli.transport = { request, _ in
            if request.command == .sshGreeting {
                if stage == "before" { boot = UUID() }
                if stage == "disabled" { vm.account = Account(remoteLogin: false, autoLogin: false, keys: []) }
                return Response(greeting: GreetingResponse(hostAlias: vm.hostAlias, address: vm.ip, issue: .denied),
                                bootID: stage == "missing boot" ? nil : original)
            }
            return Response(machines: [Status(machine: vm, state: "running")], bootID: boot)
        }
        cli.localGreeting = { _, _ in throw SSHProbeIssue.denied }
        cli.provisioningExchange = { _, _ in
            checked = true
            if stage == "during" { boot = UUID() }
            if stage == "unavailable" { throw Failure("Test tool unavailable.") }
            return true
        }
        cli.readPassword = { _ in prompted = true; boot = UUID(); return "fixture" }
        cli.rotateKeys = { _, _ in Issue.record("Unexpected rotation") }
        #expect(throws: Failure.self) {
            try cli.run(["provision", "dev", "--rotate-host-keys", "--password-stdin"])
        }
        #expect(checked == ["during", "prompt", "unavailable"].contains(stage))
        #expect(prompted == (stage == "prompt"))
    }

    @Test func exchangeUsesRemainingBudget() throws {
        var cli = testCLI()
        let boot = UUID(), vm = sample()
        cli.transport = { _, _ in Response(machines: [Status(machine: vm, state: "running")], bootID: boot) }
        var attempts = 0
        cli.provisioningExchange = { _, _ in attempts += 1; return false }
        let failure = try #require(throws: Failure.self) {
            try cli.waitForProvisioningExchange(vm, boot: boot, deadline: .now() + .milliseconds(100))
        }
        #expect(attempts == 1)
        #expect(failure.code == 124)
    }

    @Test(.serialized, arguments: ["valid", "wrong host", "short key", "stderr only", "failed"])
    func subprocessContract(_ scenario: String) throws {
        let prefix = Data([0, 0, 0, 11]) + Data("ssh-ed25519".utf8) + Data([0, 0, 0, 32])
        let key = prefix + Data(repeating: 1, count: 32)
        let ip = sample().ip
        let script = try temporaryFile("""
        #!/bin/sh
        test "$*" = "-4 -T 5 -t ed25519 \(ip)" || exit 2
        test -z "$SSH_AUTH_SOCK$SSH_ASKPASS" || exit 3
        if read -r input; then exit 4; fi
        echo '\(scenario == "wrong host" ? "192.168.65.10" : ip) ssh-ed25519 \(scenario == "short key" ? "YQ==" : key.base64EncodedString())' \(scenario == "stderr only" ? ">&2" : "")
        exit \(scenario == "failed" ? 1 : 0)
        """)
        defer { try? FileManager.default.removeItem(at: script) }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        let result = try ProvisioningReadiness.exchange(ip, until: .now() + 5, executable: script)
        #expect(result == (scenario == "valid"))
    }

    @Test(arguments: ["192.168.64.0/24", "-f", "dev", "192.168.64.10,192.168.65.10", "192.168.64.10\0suffix"])
    func acceptsOnlySingleIPv4(_ address: String) {
        #expect(throws: Failure.self) {
            try ProvisioningReadiness.exchange(address, until: .now() + 1, executable: URL(fileURLWithPath: "/nonexistent"))
        }
    }
}
