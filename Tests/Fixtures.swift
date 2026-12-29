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

// Version 1 had no required version field. Keep both legacy encodings in every transport test.
let incompatibleProtocolVersions: [Int?] = [nil, 1, 999]

extension Tag {
    @Tag static var storage: Self
    @Tag static var concurrency: Self
}

/// Each invocation gets empty configuration and must explicitly opt into a transport.
func testCLI() -> CLI {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var cli = CLI()
    cli.layerCache = { nil }
    cli.settings = Settings(file: directory.appendingPathComponent("config.json"), environment: [:])
    cli.colors = TerminalColors(environment: [:], stdoutTTY: false, stderrTTY: false)
    cli.transport = { request, _, _ in throw unexpected("synchronous request for \(request.command)") }
    cli.asyncTransport = { request, _ in throw unexpected("asynchronous request for \(request.command)") }
    cli.readPassword = { _ in throw unexpected("password prompt") }
    return cli
}

private func unexpected(_ operation: String, sourceLocation: SourceLocation = #_sourceLocation) -> Failure {
    Issue.record("Unexpected \(operation)", sourceLocation: sourceLocation)
    return Failure("Unexpected \(operation)")
}

/// An isolated substitute for a mounted guest Data volume, owned by the test process.
func withGuestRoot(_ test: (URL, Int32, dev_t) throws -> Void) throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: root.appendingPathComponent("Library/LaunchDaemons"), withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let fd = open(root.path, O_RDONLY | O_DIRECTORY)
    try #require(fd >= 0)
    defer { close(fd) }
    var info = stat()
    try #require(fstat(fd, &info) == 0)
    try test(root, fd, info.st_dev)
}
