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
    /// How a local SSH client delivers output.
    enum Output: Sendable {
        /// Inherit the terminal streams.
        case terminal
        /// Capture standard output for JSON and preserve stderr.
        case json
        /// Limit counter output and keep simultaneous SSH errors off the terminal.
        case metrics
        /// Capture only a small response and classify SSH errors without echoing stderr.
        case probe(ContinuousClock.Instant)
    }
    /// Builds batch options that require an already trusted per-VM host key and a short connection timeout.
    static func arguments(_ machine: Machine) -> [String] {
        ["-o","HostKeyAlias=\(machine.hostAlias)", "-o","BatchMode=yes",
         "-o","StrictHostKeyChecking=yes","-o","ConnectTimeout=10"]
    }

    /// Preserve a single literal argument when OpenSSH passes it to the remote shell.
    static func quote(_ word: String) -> String {
        "'" + word.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Quotes each argument as a literal shell word before joining the remote command.
    static func shell(_ words: [String]) -> String {
        words.map(quote).joined(separator: " ")
    }

    /// Runs a local subprocess for the selected guest, optionally racing a deadline.
    ///
    /// - Parameters:
    ///   - machine: The guest associated with the result.
    ///   - executable: The local executable path.
    ///   - args: Arguments passed directly to the process.
    ///   - timeout: A per-process limit in seconds, or nil to wait for completion.
    ///   - output: Terminal streams, captured JSON output, or bounded guest metrics.
    /// - Returns: The process exit code and any captured output.
    /// - Throws: A launch or capture error, or a timeout with code 124. A remote process can outlive the local timeout.
    static func run(_ machine: Machine, executable: String, args: [String],
                    timeout: Int?, output: Output) async throws -> RemoteResult {
        try await withThrowingTaskGroup(of: RemoteResult.self) { group in
            group.addTask {
                try Task.checkCancellation()
                let target = Subprocess.Executable.path(FilePath(executable))
                let status: Subprocess.TerminationStatus
                var text: String?
                switch output {
                case .probe:
                    let result = try await Subprocess.run(target, arguments: .init(args),
                        output: .string(limit: 4096), error: .string(limit: 16 * 1024))
                    status = result.terminationStatus
                    if case .exited(255) = status {
                        if let delay = GuestReadiness.connectionDelay(result.standardError, machine: machine) {
                            throw delay
                        }
                        throw GuestReadiness.sshFailure(result.standardError)
                    }
                    text = result.standardOutput
                case .metrics:
                    let result = try await Subprocess.run(target, arguments: .init(args),
                        output: .string(limit: 16 * 1024), error: .discarded)
                    status = result.terminationStatus
                    text = result.standardOutput
                case .json:
                    let result = try await Subprocess.run(target, arguments: .init(args),
                        output: .string(limit: 4 * 1024 * 1024), error: .currentStandardError)
                    status = result.terminationStatus
                    text = result.standardOutput
                case .terminal:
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
            if case .probe(let deadline) = output {
                group.addTask {
                    try await Task.sleep(until: deadline, clock: .continuous)
                    throw Failure("Guest readiness probe timed out.", code: 124)
                }
            } else if let timeout {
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

    /// Establish a new connection for readiness even if the operator normally shares SSH sessions.
    static func sshArguments(_ machine: Machine, command: String, output: Output) -> [String] {
        var options = arguments(machine)
        if case .probe = output {
            options += ["-S", "none", "-o", "ClearAllForwardings=yes", "-o", "UpdateHostKeys=no"]
        }
        return options + ["-T", "\(machine.user)@\(machine.ip)", command]
    }

    /// Executes one prepared command over noninteractive SSH without a pseudo-terminal.
    static func ssh(_ machine: Machine, command: String, timeout: Int?, output: Output) async throws -> RemoteResult {
        try await run(machine, executable: "/usr/bin/ssh",
                      args: sshArguments(machine, command: command, output: output),
                      timeout: timeout, output: output)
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
        if let name = action.name { targets = [try await inspectAsync(name)] }
        else { targets = try await sendAsync(Request(command: .ps)).machines.filter { $0.state == "running" } }
        guard !targets.isEmpty else { throw Failure("No running guests.") }
        var results = [RemoteResult]()
        for row in targets {
            try Task.checkCancellation()
            guard row.state == "running" else { throw Failure("Start \(row.machine.name) first.") }
            if action.all && !asJSON && !quiet { diagnostics?("→ \(row.machine.name)") }
            do {
                results.append(try await Remote.ssh(row.machine, command: Remote.shell(action.command),
                                                    timeout: seconds, output: asJSON ? .json : .terminal))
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
        let row = try await inspectAsync(endpoint.name)
        guard row.state == "running" else { throw Failure("Start \(endpoint.name) first.") }
        let m = row.machine
        let local = URL(fileURLWithPath: from == nil ? action.source : action.destination).path
        let remote = "\(m.user)@\(m.ip):\(endpoint.path)"
        let paths = from == nil ? [local, remote] : [remote, local]
        if dryRun { return try result("Would copy \(action.source) to \(action.destination).") }
        let transfer = try await Remote.run(m, executable: "/usr/bin/scp",
            args: Remote.arguments(m) + ["-r","--"] + paths, timeout: Int(seconds), output: asJSON ? .json : .terminal)
        guard transfer.exitCode == 0 else { throw Failure("Copy failed. Check trusted SSH keys and both paths.", code: transfer.exitCode) }
        try result("Copy complete.")
    }
}
