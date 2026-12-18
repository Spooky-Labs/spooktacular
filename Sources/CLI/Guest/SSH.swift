import Foundation
import Network
import Synchronization

/// Hands an interactive session or command to the system SSH client.
///
/// The normal path replaces the CLI process. An explicit SSH shutdown launches a child so the parent can still observe guest state.
///
/// - Parameters:
///   - status: A current observation of a running VM.
///   - command: Literal remote arguments, or an empty array for a shell.
///   - shutdown: Whether to retain the CLI and request a terminal for guest shutdown.
func ssh(_ status: Status, command: [String], shutdown: Bool = false) throws {
    guard status.state == "running" else { throw Failure("Start the machine first.") }
    let machine = status.machine
    // OpenSSH joins the remote arguments with spaces before invoking the shell.
    let remote = command.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    var arguments = ["/usr/bin/ssh", "-o", "HostKeyAlias=\(machine.hostAlias)"]
    if shutdown { arguments.append("-t") }
    arguments += ["\(machine.user)@\(machine.ip)"] + remote
    var argv = arguments.map { strdup($0) }
    defer { argv.forEach { free($0) } }
    guard !argv.contains(where: { $0 == nil }) else { throw Failure("Cannot allocate SSH arguments.") }
    argv.append(nil)
    // Keep OpenSSH in the foreground process group so it can read the TTY.
    if shutdown {
        // Only this path needs the parent CLI to survive and observe VM state.
        var pid = pid_t()
        let code = posix_spawn(&pid, arguments[0], nil, nil, &argv, environ)
        guard code == 0 else { throw Failure(String(cString: strerror(code))) }
        var result: Int32 = 0
        while waitpid(pid, &result, 0) < 0 {
            if errno != EINTR { throw Failure(String(cString: strerror(errno))) }
        }
        // A shutdown can close the SSH transport (255) before a clean exit.
        // The daemon must confirm the VM actually stopped in either case.
        guard result == 0 || result == (255 << 8) else { throw Failure("Guest shutdown failed.") }
        return
    }
    // Dashboard signal handlers must not survive the handoff to OpenSSH.
    for number in [SIGINT, SIGTERM, SIGHUP] { signal(number, SIG_DFL) }
    execv(arguments[0], &argv)
    throw Failure("Cannot start OpenSSH: \(String(cString: strerror(errno)))")
}

// A launch-on-demand SSH server can accept TCP long before it starts sshd.
// Read its identification line without authenticating or changing known_hosts.
/// A bounded parser for an SSH server's identification line.
struct SSHGreeting {
    private var bytes = Data()
    /// Whether a supported greeting was received.
    private(set) var ready = false

    // Return true once we have a definitive answer. Allow pre-banner lines
    // and fragmented reads, but don't wait indefinitely for an unrelated service.
    /// Feeds a fragment into the parser.
    ///
    /// - Returns: True when parsing is finished, including invalid input. Check ``ready`` to determine success.
    mutating func consume(_ data: Data) -> Bool {
        bytes.append(data)
        guard bytes.count <= 8192 else { return true }
        for line in bytes.split(separator: 10, omittingEmptySubsequences: false).dropLast() {
            guard line.starts(with: "SSH-".utf8) else { continue }
            let id = line.last == 13 ? line.dropLast() : line[...]
            ready = id.count <= 253 && ["SSH-2.0-", "SSH-1.99-"].contains { prefix in
                id.starts(with: prefix.utf8) && id.count > prefix.utf8.count
            }
            return true
        }
        return false
    }
}

/// The last observed stage of the SSH greeting probe.
enum SSHProbeIssue: Error, Equatable {
    /// Network.framework explicitly reported a local network policy denial.
    case denied
    /// The destination refused port 22.
    case refused
    /// No usable route to the guest was reported.
    case unreachable
    /// The TCP connection did not become ready.
    case connection
    /// TCP opened but no valid SSH identification line arrived.
    case greeting

    /// Classify only an explicit policy signal as a privacy denial.
    static func classify(_ error: NWError, reason: NWPath.UnsatisfiedReason?) -> Self {
        if reason == .localNetworkDenied { return .denied }
        switch error {
        case .posix(.ECONNREFUSED): return .refused
        case .posix(.ENETUNREACH), .posix(.EHOSTUNREACH), .posix(.ENETDOWN): return .unreachable
        default: return .connection
        }
    }

    /// Advice specific to the failed stage without logging guest data.
    var explanation: String {
        switch self {
        case .denied:
            return "macOS denied local network access. Check Privacy & Security > Local Network on the host and retry from the same launch context."
        case .refused: return "TCP port 22 refused the connection."
        case .unreachable: return "No route to the guest."
        case .connection: return "TCP port 22 did not connect."
        case .greeting: return "TCP connected without a valid SSH greeting."
        }
    }
}

private final class SSHProbe: Sendable {
    let connection: NWConnection
    let finished = DispatchSemaphore(value: 0)
    let events = AsyncStream.makeStream(of: Result<Bool, SSHProbeIssue>.self, bufferingPolicy: .bufferingNewest(1))
    let greeting = Mutex(SSHGreeting())
    let state = Mutex<(connected: Bool, result: Result<Bool, SSHProbeIssue>?)>((false, nil))

    init(_ ip: String) {
        connection = NWConnection(host: .init(ip), port: 22, using: .tcp)
    }

    func finish(_ result: Result<Bool, SSHProbeIssue>) {
        let accepted = state.withLock {
            guard $0.result == nil else { return false }
            $0.result = result
            return true
        }
        guard accepted else { return }
        finished.signal()
        events.continuation.yield(result)
        events.continuation.finish()
    }

    func read() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [weak self] data, _, done, error in
            guard let self else { return }
            if let data, greeting.withLock({ $0.consume(data) }) {
                finish(greeting.withLock { $0.ready } ? .success(true) : .failure(.greeting))
            } else if done || error != nil {
                finish(.failure(.greeting))
            } else {
                read()
            }
        }
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] next in
            guard let self else { return }
            switch next {
            case .ready:
                state.withLock { $0.connected = true }
                read()
            case .failed(let error), .waiting(let error):
                let issue = SSHProbeIssue.classify(error, reason: connection.currentPath?.unsatisfiedReason)
                finish(.failure(issue == .connection && state.withLock { $0.connected } ? .greeting : issue))
            default: break
            }
        }
        connection.start(queue: .global())
    }

    func checkAsync(until deadline: ContinuousClock.Instant) async throws -> Bool {
        let timer = Task {
            try await Task.sleep(until: deadline, clock: .continuous)
            finish(.failure(state.withLock { $0.connected ? .greeting : .connection }))
        }
        defer {
            timer.cancel()
            connection.cancel()
        }
        try Task.checkCancellation()
        start()
        for await result in events.stream {
            try Task.checkCancellation()
            return try result.get()
        }
        throw CancellationError()
    }

    func check(until deadline: DispatchTime) throws -> Bool {
        start()
        defer { connection.cancel() }
        _ = finished.wait(timeout: deadline)
        return try state.withLock { $0.result ?? .failure($0.connected ? .greeting : .connection) }.get()
    }
}

/// Checks for an SSH greeting on port 22 by an absolute deadline without attempting login.
func probeSSH(_ ip: String, until deadline: DispatchTime) throws -> Bool {
    let probe = SSHProbe(ip)
    return try withExtendedLifetime(probe) { try probe.check(until: deadline) }
}

/// Probe without blocking a cooperative executor thread during diagnostics.
func probeSSHAsync(_ ip: String, until deadline: ContinuousClock.Instant) async throws -> Bool {
    let probe = SSHProbe(ip)
    return try await probe.checkAsync(until: deadline)
}

extension CLI {
    /// Verifies that the named guest is still running at the expected address with the same SSH identity.
    func checkSSHGuest(_ machine: Machine) throws {
        try checkSSHGuest(machine, current: inspect(machine.name))
    }

    /// Reject stale results if the guest changed during an asynchronous probe.
    func checkSSHGuest(_ machine: Machine, current: Status) throws {
        guard current.state == "running" else { throw Failure("Guest stopped before SSH became available.") }
        guard current.machine.hostAlias == machine.hostAlias, current.machine.ip == machine.ip else {
            throw Failure("The VM identity or address changed while waiting for SSH. Check spook inspect \(machine.name).")
        }
    }

    /// Waits for a running VM to send an SSH greeting.
    ///
    /// - Parameters:
    ///   - machine: The expected identity and address.
    ///   - timeout: The total probe budget in seconds.
    /// - Throws: An error if Remote Login is disabled, the machine changes, or the deadline expires.
    ///
    /// Receiving a greeting neither verifies the host key nor authenticates the user.
    func waitForSSH(_ machine: Machine, timeout: TimeInterval) throws {
        guard machine.account?.remoteLogin != false else { throw Failure("Remote Login is disabled.") }
        let deadline = DispatchTime.now() + timeout
        var last = SSHProbeIssue.connection
        while DispatchTime.now() < deadline {
            try checkSSHGuest(machine)
            do {
                if try sshReady(machine.ip, min(deadline, .now() + 10)) { return }
            } catch let issue as SSHProbeIssue {
                if issue == .denied { throw Failure("\(machine.ip) — \(issue.explanation)") }
                last = issue
            }
            let now = DispatchTime.now()
            guard now < deadline else { break }
            Thread.sleep(forTimeInterval: min(2, Double(deadline.uptimeNanoseconds - now.uptimeNanoseconds) / 1e9))
        }
        throw Failure("No SSH greeting at reserved address \(machine.ip) within \(Int(timeout)) seconds. \(last.explanation) Check Remote Login and the DHCP lease for \(machine.mac). Retry with spook wait \(machine.name).")
    }
}
