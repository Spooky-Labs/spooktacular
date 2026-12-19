import Foundation
import Testing
@testable import SpookCore

func sample(_ name: String = "dev", firstBoot: Bool = false, subnet: String = "192.168.64") -> Machine {
    Machine(name: name, guest: .macos, user: "builder", cpus: 2, memory: 4 * gib,
            disk: 32 * gib, mac: "02:00:00:00:00:01", subnet: subnet, firstBoot: firstBoot)
}

func temporaryFile(_ text: String) throws -> URL {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try Data(text.utf8).write(to: path)
    return path
}

extension Tag {
    @Tag static var guestSSH: Self
    @Tag static var storage: Self
    @Tag static var concurrency: Self
}

/// Each invocation gets empty configuration and must explicitly opt into a transport.
func testCLI() -> CLI {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var cli = CLI()
    cli.settings = Settings(file: directory.appendingPathComponent("config.json"), environment: [:])
    cli.colors = TerminalColors(environment: [:], stdoutTTY: false, stderrTTY: false)
    cli.transport = { request, _ in throw unexpected("synchronous request for \(request.command)") }
    cli.asyncTransport = { request, _ in throw unexpected("asynchronous request for \(request.command)") }
    cli.readPassword = { _ in throw unexpected("password prompt") }
    cli.connect = { _, _, _ in throw unexpected("SSH connection") }
    cli.localGreeting = { _, _ in throw unexpected("local SSH greeting") }
    cli.provisioningExchange = { _, _ in throw unexpected("provisioning key exchange") }
    cli.localGreetingAsync = { _, _ in throw unexpected("async local SSH greeting") }
    cli.guestProbe = { _, _, _ in throw unexpected("guest probe") }
    cli.authorize = { _, _, _ in throw unexpected("key installation") }
    cli.shutdownWithPassword = { _, _ in throw unexpected("guest shutdown") }
    cli.rotateKeys = { _, _ in throw unexpected("key rotation") }
    cli.createAccount = { _, _, _, _ in throw unexpected("account creation") }
    cli.setupScript = { _, _ in throw unexpected("setup script") }
    return cli
}

private func unexpected(_ operation: String, sourceLocation: SourceLocation = #_sourceLocation) -> Failure {
    Issue.record("Unexpected \(operation)", sourceLocation: sourceLocation)
    return Failure("Unexpected \(operation)")
}
