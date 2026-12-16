import Foundation
import Network
import Synchronization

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
struct SSHGreeting {
    private var bytes = Data()
    private(set) var ready = false

    // Return true once we have a definitive answer. Allow pre-banner lines
    // and fragmented reads, but don't wait indefinitely for an unrelated service.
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

private final class SSHProbe: Sendable {
    let connection: NWConnection
    let finished = DispatchSemaphore(value: 0)
    let greeting = Mutex(SSHGreeting())

    init(_ ip: String) {
        connection = NWConnection(host: .init(ip), port: 22, using: .tcp)
    }

    func read() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1024) { [weak self] data, _, done, error in
            guard let self else { return }
            if let data, greeting.withLock({ $0.consume(data) }) {
                finished.signal()
            } else if done || error != nil {
                finished.signal()
            } else {
                read()
            }
        }
    }

    func check(until deadline: DispatchTime) -> Bool {
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready: self?.read()
            case .failed, .waiting: self?.finished.signal()
            default: break
            }
        }
        connection.start(queue: .global())
        defer { connection.cancel() }
        guard finished.wait(timeout: deadline) == .success else { return false }
        return greeting.withLock { $0.ready }
    }
}

func probeSSH(_ ip: String, until deadline: DispatchTime) -> Bool {
    let probe = SSHProbe(ip)
    return withExtendedLifetime(probe) { probe.check(until: deadline) }
}

extension CLI {
    func waitForSSH(_ machine: Machine, timeout: TimeInterval) throws {
        guard machine.account?.remoteLogin != false else { throw Failure("Remote Login is disabled.") }
        let deadline = DispatchTime.now() + timeout
        while DispatchTime.now() < deadline {
            guard try inspect(machine.name).state == "running" else { throw Failure("Guest stopped before SSH became available.") }
            if try sshReady(machine.ip, min(deadline, .now() + 10)) { return }
            let now = DispatchTime.now()
            guard now < deadline else { break }
            Thread.sleep(forTimeInterval: min(2, Double(deadline.uptimeNanoseconds - now.uptimeNanoseconds) / 1e9))
        }
        throw Failure("The guest did not send an SSH greeting within \(Int(timeout)) seconds. Retry with spook wait or spook provision.")
    }
}
