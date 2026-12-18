import Foundation
import Network
import Synchronization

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

extension SSHProbeIssue {
    /// Classify only an explicit policy signal as a privacy denial.
    static func classify(_ error: NWError, reason: NWPath.UnsatisfiedReason?) -> Self {
        if reason == .localNetworkDenied { return .denied }
        switch error {
        case .posix(.ECONNREFUSED): return .refused
        case .posix(.ENETUNREACH), .posix(.EHOSTUNREACH), .posix(.ENETDOWN): return .unreachable
        default: return .connection
        }
    }
}

private final class SSHProbe: Sendable {
    let connection: NWConnection
    let notify: @Sendable (Result<Void, SSHProbeIssue>) -> Void
    let greeting = Mutex(SSHGreeting())
    let state = Mutex<(connected: Bool, result: Result<Void, SSHProbeIssue>?)>((false, nil))

    init(_ ip: String, notify: @escaping @Sendable (Result<Void, SSHProbeIssue>) -> Void) {
        self.notify = notify
        connection = NWConnection(host: .init(ip), port: 22, using: .tcp)
    }

    func finish(_ result: Result<Void, SSHProbeIssue>) {
        let accepted = state.withLock {
            guard $0.result == nil else { return false }
            $0.result = result
            return true
        }
        if accepted { notify(result) }
    }

    func read() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [weak self] data, _, done, error in
            guard let self else { return }
            if let data, greeting.withLock({ $0.consume(data) }) {
                finish(greeting.withLock { $0.ready } ? .success(()) : .failure(.greeting))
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

    func timeout() {
        finish(.failure(state.withLock { $0.connected ? .greeting : .connection }))
    }
}

/// Read one identification line without blocking the daemon or authenticating.
func probeSSHAsync(_ ip: String, until deadline: ContinuousClock.Instant) async throws {
    try Task.checkCancellation()
    guard deadline > .now else { throw SSHProbeIssue.connection }
    let events = AsyncStream.makeStream(of: Result<Void, SSHProbeIssue>.self, bufferingPolicy: .bufferingNewest(1))
    let probe = SSHProbe(ip) { result in
        events.continuation.yield(result)
        events.continuation.finish()
    }
    let timer = Task {
        try await Task.sleep(until: deadline, clock: .continuous)
        probe.timeout()
    }
    defer {
        timer.cancel()
        probe.connection.cancel()
    }
    probe.start()
    for await result in events.stream {
        try Task.checkCancellation()
        return try result.get()
    }
    throw CancellationError()
}

/// Read a greeting on the synchronous CLI path only. The daemon and doctor use the suspending variant.
@available(*, noasync, message: "Use probeSSHAsync from an asynchronous context")
func probeSSH(_ ip: String, until deadline: DispatchTime) throws {
    guard DispatchTime.now() < deadline else { throw SSHProbeIssue.connection }
    let done = DispatchSemaphore(value: 0)
    let probe = SSHProbe(ip) { _ in done.signal() }
    defer { probe.connection.cancel() }
    probe.start()
    if done.wait(timeout: deadline) == .timedOut { probe.timeout() }
    guard let result = probe.state.withLock({ $0.result }) else { throw SSHProbeIssue.connection }
    try result.get()
}
