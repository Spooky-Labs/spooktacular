import Foundation

/// Read-only readiness checks, independent of any runner registration or setup.
enum GuestReadiness {
    /// Accept an ASCII DNS name only. Do not allow options, URLs, credentials or ports.
    static func validate(_ host: String) throws {
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard host.utf8.count <= 253, labels.count >= 2,
              labels.allSatisfy({ $0.wholeMatch(of: #/[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?/#) != nil }),
              labels.last?.contains(where: \.isLetter) == true else {
            throw Failure("Use a DNS hostname such as github.com for --https.", code: 2)
        }
    }

    /// A transport failure before authentication. Only a read-only readiness command may retry it.
    struct Connecting: Error {
        /// A fixed diagnostic, never the SSH client's untrusted stderr.
        let reason: String
    }

    /// Match only OpenSSH connection errors for the intended guest, never an arbitrary exit 255.
    static func connectionDelay(_ stderr: String, machine: Machine) -> Connecting? {
        let line = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = "ssh: connect to host \(machine.ip) port 22: "
        switch line {
        case prefix + "Connection refused": return Connecting(reason: "SSH port 22 refused the connection")
        case prefix + "Operation timed out", prefix + "Connection timed out", "Connection timed out during banner exchange":
            return Connecting(reason: "SSH connection timed out")
        case prefix + "No route to host", prefix + "Network is unreachable":
            return Connecting(reason: "no route to the SSH server")
        default: return nil
        }
    }

    /// Never print untrusted SSH diagnostics or offer to disable verification.
    static func sshFailure(_ stderr: String) -> Failure {
        if stderr.contains("Host key verification failed") || stderr.contains("REMOTE HOST IDENTIFICATION HAS CHANGED") {
            return Failure("SSH host key verification failed. Verify the guest fingerprint before trusting it.")
        }
        if stderr.contains("Permission denied") {
            return Failure("SSH authentication failed. Check the guest account and the keys available to this process.")
        }
        return Failure("Batch SSH failed. Check connectivity, the guest host key and key login in this launch context.")
    }

    /// Return a retryable failure description or throw on a permanent error.
    static func retryReason(_ result: RemoteResult) throws -> String? {
        switch result.exitCode {
        case 0:
            let text = result.stdout?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard text.utf8.count == 3, let status = Int(text) else { throw Failure("Invalid guest HTTPS response.") }
            switch status {
            case 200...399: return nil
            case 408, 429, 500, 502, 503, 504: return "HTTP \(status)"
            default: throw Failure("Guest HTTPS returned HTTP \(status). Check the endpoint and its HEAD policy.")
            }
        case 5, 6: return "DNS lookup failed"
        case 7: return "TCP connection failed"
        case 28: return "request timed out"
        case 52, 55, 56: return "connection interrupted"
        case 35, 51, 60, 77: throw Failure("Guest TLS verification or handshake failed. Check the certificate, guest clock and trust store.")
        case 255: throw sshFailure("")
        default: throw Failure("Guest HTTPS probe failed with exit status \(result.exitCode). Check curl and proxy settings.")
        }
    }
}

extension CLI {
    /// Revalidate the guest without extending the original readiness deadline.
    private func checkSSHGuest(_ machine: Machine, deadline: ContinuousClock.Instant) async throws {
        try checkSSHGuest(machine, current: await inspectAsync(machine.name, deadline: deadline))
    }

    /// Resolve the running guest without opening a second network connection from the CLI.
    func sshTarget(_ name: String, deadline: ContinuousClock.Instant) async throws -> Machine {
        let initial = try await inspectAsync(name, deadline: deadline)
        let machine = initial.machine
        try checkSSHGuest(machine, current: initial)
        guard machine.account?.remoteLogin != false else { throw Failure("Remote Login is disabled.") }
        return machine
    }

    /// Doctor keeps the operator probe inside the service's original ten-second window.
    private func diagnoseGreeting(_ machine: Machine, name: String) async throws -> Check {
        let deadline = ContinuousClock.now + .seconds(10)
        let request = greetingRequest(machine, milliseconds: 10_000)
        let response = try await sendAsync(request, deadline: deadline + .seconds(1))
        let issue = try greetingIssue(response, machine: machine)
        guard issue == .denied else {
            return Check(name: name, ok: issue == nil, remedy: issue?.explanation ?? "")
        }
        let boot = try fallbackBoot(response)
        var last = SSHProbeIssue.connection
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            let received: Bool
            do {
                try await localGreetingAsync(machine.ip, deadline)
                received = true
            } catch let failure as SSHProbeIssue {
                if failure == .denied { throw Failure(SSHProbeIssue.bothDenied) }
                last = failure
                received = false
                try await Task.sleep(until: min(deadline, .now + .seconds(2)), clock: .continuous)
            }
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { break }
            let current = try await sendAsync(Request(command: .inspect, name: machine.name), deadline: deadline)
            try validateBoot(current, machine: machine, boot: boot)
            if received {
                return Check(name: name, ok: true, remedy: "",
                             advisory: "macOS denied spookd Local Network access. spook verified the greeting in this session.")
            }
        }
        return Check(name: name, ok: false, remedy: "\(SSHProbeIssue.denied.explanation) Operator check failed. \(last.explanation)")
    }

    /// Report service readiness and the operator's login independently for the same running guest.
    func diagnoseGuest(_ name: String, hostChecks: [Check]) async throws {
        var checks = hostChecks
        let greeting = "Guest SSH greeting"
        let login = "Guest batch SSH login"
        let machine: Machine
        do {
            machine = try await sshTarget(name, deadline: .now + .seconds(10))
        } catch {
            try Task.checkCancellation()
            checks.append(Check(name: greeting, ok: false, remedy: error.localizedDescription))
            return try reportChecks(checks)
        }
        do {
            checks.append(try await diagnoseGreeting(machine, name: greeting))
        } catch {
            try Task.checkCancellation()
            checks.append(Check(name: greeting, ok: false, remedy: error.localizedDescription))
        }
        do {
            let deadline = ContinuousClock.now + .seconds(15)
            try await checkSSHGuest(machine, deadline: deadline)
            let result = try await guestProbe(machine, "true", deadline)
            guard result.exitCode == 0 else { throw GuestReadiness.sshFailure("") }
            try await checkSSHGuest(machine, deadline: deadline)
            checks.append(Check(name: login, ok: true, remedy: ""))
        } catch {
            try Task.checkCancellation()
            let message = (error as? GuestReadiness.Connecting)?.reason ?? error.localizedDescription
            checks.append(Check(name: login, ok: false, remedy: message))
        }
        try reportChecks(checks)
    }

    /// Wait for a fresh authenticated connection to one boot. Only pre-login transport failures can retry.
    func waitForLogin(_ name: String, started: (machine: Machine, boot: UUID)? = nil,
                      deadline: ContinuousClock.Instant) async throws {
        var delay = 1
        var last = "No SSH login completed."
        func expired() -> Failure {
            Failure("SSH login to \(name) timed out. \(last) Check spook doctor --guest \(name).", code: 124)
        }
        func inspectBoot() async throws -> Response {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { throw expired() }
            do {
                let response = try await sendAsync(Request(command: .inspect, name: name), deadline: deadline)
                guard ContinuousClock.now < deadline else { throw expired() }
                return response
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if ContinuousClock.now >= deadline { throw expired() }
                throw error
            }
        }
        var current = try await inspectBoot()
        guard let status = current.machines.first, status.machine.name == name else {
            throw Failure("Missing guest identity. Check spook inspect \(name).")
        }
        let machine = started?.machine ?? status.machine
        try checkSSHGuest(machine, current: status)
        guard let boot = started?.boot ?? current.bootID else {
            throw Failure("Missing VM boot identity. Update the CLI and service together.")
        }
        while true {
            try validateBoot(current, machine: machine, boot: boot)
            guard current.machines.first?.machine.account?.remoteLogin != false else {
                throw Failure("Remote Login is disabled.")
            }
            do {
                let response = try await guestProbe(machine, "true", min(deadline, .now + .seconds(15)))
                try Task.checkCancellation()
                guard ContinuousClock.now < deadline else { throw expired() }
                guard response.exitCode == 0, response.machine == name else {
                    throw GuestReadiness.sshFailure("")
                }
            } catch let pending as GuestReadiness.Connecting {
                last = pending.reason + "."
                try await Task.sleep(until: min(deadline, .now + .seconds(delay)), clock: .continuous)
                delay = min(8, delay * 2)
                current = try await inspectBoot()
                continue
            }
            try validateBoot(await inspectBoot(), machine: machine, boot: boot)
            return
        }
    }

    /// Retry only a side-effect-free HEAD request within the remaining SSH wait budget.
    func waitForHTTPS(_ machine: Machine, host: String, deadline: ContinuousClock.Instant) async throws {
        var delay = 1
        var last = "no time left to start SSH"
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            try await checkSSHGuest(machine, deadline: deadline)
            guard ContinuousClock.now < deadline else { break }
            let seconds = max(1, min(15, Int(ContinuousClock.now.duration(to: deadline).components.seconds)))
            let command = Remote.shell(["curl", "-q", "--head", "--silent", "--output", "/dev/null",
                                        "--proto", "=https", "--max-time", String(seconds),
                                        "--connect-timeout", "8", "--write-out", "%{http_code}", "https://\(host)/"])
            let retry: String?
            do {
                let response = try await guestProbe(machine, command, min(deadline, .now + .seconds(25)))
                try Task.checkCancellation()
                retry = try GuestReadiness.retryReason(response)
            } catch let pending as GuestReadiness.Connecting {
                retry = pending.reason
            } catch let error as Failure where error.code == 124 {
                throw Failure("Guest HTTPS probe for \(host) timed out during batch SSH or the request. Check spook doctor --guest \(machine.name).", code: 124)
            }
            if let reason = retry {
                last = reason
                try await Task.sleep(until: min(deadline, .now.advanced(by: .seconds(delay))), clock: .continuous)
                delay = min(8, delay * 2)
            } else {
                try await checkSSHGuest(machine, deadline: deadline)
                try result("Guest HTTPS responded at \(host) over verified SSH.")
                return
            }
        }
        throw Failure("Guest HTTPS check failed for \(host). Last result — \(last). Check guest DNS, routing, TCP 443 and proxy settings.", code: 124)
    }
}
