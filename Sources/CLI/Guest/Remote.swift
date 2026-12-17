import Foundation
import Subprocess
import System

/// The outcome of one noninteractive guest command or file transfer.
struct RemoteResult: Codable, Sendable {
    /// The machine that received the operation.
    let machine: String
    /// The exit status, or 128 plus the terminating signal.
    let exitCode: Int32
    /// Captured standard output when requested.
    let stdout: String?
}

/// Shared OpenSSH argument construction, quoting, and bounded subprocess execution.
enum Remote {
    /// Builds batch options that require an already trusted per-VM host key and a short connection timeout.
    static func arguments(_ machine: Machine) -> [String] {
        ["-o","HostKeyAlias=\(machine.hostAlias)", "-o","BatchMode=yes",
         "-o","StrictHostKeyChecking=yes","-o","ConnectTimeout=10"]
    }

    /// Quotes each argument as a literal shell word before joining the remote command.
    static func shell(_ words: [String]) -> String {
        words.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }.joined(separator: " ")
    }

    /// Runs a local subprocess for the selected guest, optionally racing a deadline.
    ///
    /// - Parameters:
    ///   - machine: The guest associated with the result.
    ///   - executable: The local executable path.
    ///   - args: Arguments passed directly to the process.
    ///   - timeout: A per-process limit in seconds, or nil to wait for completion.
    ///   - capture: Whether to capture up to 4 MiB of standard output instead of streaming it.
    /// - Returns: The process exit code and any captured output.
    /// - Throws: A launch or capture error, or a timeout with code 124. A remote process can outlive the local timeout.
    static func run(_ machine: Machine, executable: String, args: [String],
                    timeout: Int?, capture: Bool) async throws -> RemoteResult {
        try await withThrowingTaskGroup(of: RemoteResult.self) { group in
            group.addTask {
                let target = Subprocess.Executable.path(FilePath(executable))
                let status: Subprocess.TerminationStatus
                var text: String?
                if capture {
                    let result = try await Subprocess.run(target, arguments: .init(args),
                        output: .string(limit: 4 * 1024 * 1024), error: .currentStandardError)
                    status = result.terminationStatus
                    text = result.standardOutput
                } else {
                    let result = try await Subprocess.run(target, arguments: .init(args),
                        output: .currentStandardOutput, error: .currentStandardError)
                    status = result.terminationStatus
                }
                let code: Int32
                switch status {
                case .exited(let value): code = value
                case .signaled(let signal): code = 128 + signal
                @unknown default: code = 1
                }
                return RemoteResult(machine: machine.name, exitCode: code, stdout: text)
            }
            if let timeout {
                group.addTask {
                    try await Task.sleep(for: .seconds(timeout))
                    throw Failure("Timed out on \(machine.name). The remote process may still be running.", code: 124)
                }
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else { throw CancellationError() }
            return result
        }
    }

    /// Executes one prepared command over noninteractive SSH without a pseudo-terminal.
    static func ssh(_ machine: Machine, command: String, timeout: Int?, capture: Bool) async throws -> RemoteResult {
        try await run(machine, executable: "/usr/bin/ssh",
                      args: arguments(machine) + ["-T", "\(machine.user)@\(machine.ip)", command],
                      timeout: timeout, capture: capture)
    }

    /// Splits a valid VM name and path at the first colon, returning nil for a local operand.
    static func endpoint(_ value: String) -> (name: String, path: String)? {
        guard let colon = value.firstIndex(of: ":") else { return nil }
        let name = String(value[..<colon])
        guard validIdentifier(name) else { return nil }
        return (name, String(value[value.index(after: colon)...]))
    }
}

extension CLI {
    /// Runs a command sequentially on the selected guest or all running guests and reports the first nonzero exit code.
    func executeRemote(_ action: Spook.Exec) async throws {
        let seconds = try action.timeout.map { Int(try settings.timeout($0)) }
        let targets: [Status]
        if let name = action.name { targets = [try inspect(name)] }
        else { targets = try send(Request(command: .ps)).machines.filter { $0.state == "running" } }
        guard !targets.isEmpty else { throw Failure("No running guests.") }
        var results = [RemoteResult]()
        for row in targets {
            try Task.checkCancellation()
            guard row.state == "running" else { throw Failure("Start \(row.machine.name) first.") }
            if action.all && !asJSON && !quiet { diagnostics?("→ \(row.machine.name)") }
            do {
                results.append(try await Remote.ssh(row.machine, command: Remote.shell(action.command),
                                                    timeout: seconds, capture: asJSON))
            } catch let error as Failure where action.all {
                diagnostics?(error.localizedDescription)
                results.append(RemoteResult(machine: row.machine.name, exitCode: error.code, stdout: nil))
            }
        }
        if asJSON { try json(results) }
        if let failure = results.first(where: { $0.exitCode != 0 }) {
            let hint = failure.exitCode == 255
                ? " Verify SSH host trust and key login. For a password-only Mac, see spook provision --help." : ""
            throw Failure("\(failure.machine) exited with status \(failure.exitCode)." + hint, code: failure.exitCode)
        }
    }

    /// Transfers files recursively between one host path and one running guest over authenticated SCP.
    func copyFiles(_ action: Spook.Cp) async throws {
        let from = Remote.endpoint(action.source), to = Remote.endpoint(action.destination)
        guard let endpoint = from ?? to, (from == nil) != (to == nil), !endpoint.path.isEmpty else {
            throw Failure("Use one VM:path and one local path.", code: 2)
        }
        let seconds = try settings.timeout(action.timeout)
        let row = try inspect(endpoint.name)
        guard row.state == "running" else { throw Failure("Start \(endpoint.name) first.") }
        let m = row.machine
        let local = URL(fileURLWithPath: from == nil ? action.source : action.destination).path
        let remote = "\(m.user)@\(m.ip):\(endpoint.path)"
        let paths = from == nil ? [local, remote] : [remote, local]
        if dryRun { return try result("Would copy \(action.source) to \(action.destination).") }
        let transfer = try await Remote.run(m, executable: "/usr/bin/scp",
            args: Remote.arguments(m) + ["-r","--"] + paths, timeout: Int(seconds), capture: asJSON)
        guard transfer.exitCode == 0 else { throw Failure("Copy failed. Check trusted SSH keys and both paths.", code: transfer.exitCode) }
        try result("Copy complete.")
    }
}
