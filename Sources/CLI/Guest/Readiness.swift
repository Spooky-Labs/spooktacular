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

    /// Resolve the guest, require its greeting and retain its identity for batch SSH.
    func sshTarget(_ name: String, deadline: ContinuousClock.Instant) async throws -> Machine {
        let initial = try await inspectAsync(name, deadline: deadline)
        let machine = initial.machine
        try checkSSHGuest(machine, current: initial)
        guard machine.account?.remoteLogin != false else { throw Failure("Remote Login is disabled.") }
        var last = SSHProbeIssue.connection
        while ContinuousClock.now < deadline {
            do {
                try await asyncGreeting(machine.ip, min(deadline, .now + .seconds(10)))
                return machine
            } catch let issue as SSHProbeIssue {
                if issue == .denied { throw Failure("\(machine.ip) — \(issue.explanation)") }
                last = issue
            }
            try await Task.sleep(until: min(deadline, .now + .seconds(2)), clock: .continuous)
            if ContinuousClock.now < deadline {
                try await checkSSHGuest(machine, deadline: deadline)
            }
        }
        throw Failure("No SSH greeting at reserved address \(machine.ip). \(last.explanation) Check Remote Login and the DHCP lease for \(machine.mac).", code: 124)
    }

    /// Append a greeting check and, only if it passes, an authenticated no-op.
    func diagnoseGuest(_ name: String, hostChecks: [Check]) async throws {
        var checks = hostChecks
        var stage = "Guest SSH greeting"
        do {
            let machine = try await sshTarget(name, deadline: .now + .seconds(10))
            checks.append(Check(name: stage, ok: true, remedy: ""))
            stage = "Guest batch SSH login"
            let deadline = ContinuousClock.now + .seconds(15)
            try await checkSSHGuest(machine, deadline: deadline)
            let result = try await guestProbe(machine, "true", deadline)
            guard result.exitCode == 0 else { throw GuestReadiness.sshFailure("") }
            try await checkSSHGuest(machine, deadline: deadline)
            checks.append(Check(name: stage, ok: true, remedy: ""))
        } catch {
            try Task.checkCancellation()
            checks.append(Check(name: stage, ok: false, remedy: error.localizedDescription))
        }
        try reportChecks(checks)
    }

    /// Retry only a side-effect-free HEAD request within the remaining SSH wait budget.
    func waitForHTTPS(_ machine: Machine, host: String, deadline: ContinuousClock.Instant) async throws {
        var delay = 1
        var last = "no time left after SSH readiness"
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            try await checkSSHGuest(machine, deadline: deadline)
            guard ContinuousClock.now < deadline else { break }
            let seconds = max(1, min(15, Int(ContinuousClock.now.duration(to: deadline).components.seconds)))
            let command = Remote.shell(["curl", "-q", "--head", "--silent", "--output", "/dev/null",
                                        "--proto", "=https", "--max-time", String(seconds),
                                        "--connect-timeout", "8", "--write-out", "%{http_code}", "https://\(host)/"])
            let response: RemoteResult
            do {
                response = try await guestProbe(machine, command, min(deadline, .now + .seconds(25)))
            } catch let error as Failure where error.code == 124 {
                throw Failure("Guest HTTPS probe for \(host) timed out during batch SSH or the request. Check spook doctor --guest \(machine.name).", code: 124)
            }
            try Task.checkCancellation()
            if let reason = try GuestReadiness.retryReason(response) {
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
