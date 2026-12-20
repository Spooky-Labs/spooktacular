import Foundation

/// Hands an interactive session or command to the system SSH client.
///
/// The normal path replaces the CLI process. An explicit SSH shutdown launches a child so the parent can still observe guest state.
///
/// - Parameters:
///   - status: A current observation of a running VM.
///   - command: Literal remote arguments, or an empty array for a shell.
///   - shutdown: Whether to retain the CLI and request a terminal for guest shutdown.
func ssh(_ status: Status, command: [String], shutdown: Bool) throws {
    guard status.state == "running" else { throw Failure("Start the machine first.") }
    let machine = status.machine
    // OpenSSH joins the remote arguments with spaces before invoking the shell.
    let remote = command.map(Remote.quote)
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

extension CLI {
    /// Verifies that the named guest is still running at the expected address with the same SSH identity.
    func checkSSHGuest(_ machine: Machine, boot: UUID? = nil) throws {
        if let boot {
            try validateBoot(send(Request(command: .inspect, name: machine.name)), machine: machine, boot: boot)
        } else {
            try checkSSHGuest(machine, current: inspect(machine.name))
        }
    }

    /// Reject stale results if the guest changed during an asynchronous probe.
    func checkSSHGuest(_ machine: Machine, current: Status) throws {
        guard current.state == "running" else { throw Failure("Guest stopped before SSH became available.") }
        guard current.machine.name == machine.name, current.machine.hostAlias == machine.hostAlias,
              current.machine.ip == machine.ip, current.machine.user == machine.user else {
            throw Failure("The VM identity or address changed while waiting for SSH. Check spook inspect \(machine.name).")
        }
    }

    /// Request a single probe without passing any SSH credentials or destination.
    func greetingRequest(_ machine: Machine, milliseconds: Int) -> Request {
        Request(command: .sshGreeting, name: machine.name,
                greeting: GreetingRequest(hostAlias: machine.hostAlias, milliseconds: milliseconds))
    }

    /// Require the same running guest even if the daemon successfully read a banner.
    func greetingIssue(_ response: Response, machine: Machine) throws -> SSHProbeIssue? {
        guard let current = response.greeting else {
            throw Failure("Missing guest readiness response. Update the CLI and daemon together.")
        }
        guard current.hostAlias == machine.hostAlias, current.address == machine.ip else {
            throw Failure("The VM identity or address changed while waiting for SSH. Check spook inspect \(machine.name).")
        }
        return current.issue
    }

    /// Require a service-issued boot identity before checking the reserved address as the operator.
    func fallbackBoot(_ response: Response) throws -> UUID {
        guard let boot = response.bootID else {
            throw Failure("\(SSHProbeIssue.denied.explanation) Update the CLI and daemon together to enable the operator check.")
        }
        return boot
    }

    /// Discard the operator's result even if a new boot has the same name, address and host key.
    func validateBoot(_ response: Response, machine: Machine, boot: UUID) throws {
        guard response.bootID == boot, let current = response.machines.first else {
            throw Failure("The guest stopped or changed while waiting for SSH.")
        }
        try checkSSHGuest(machine, current: current)
    }

    /// Waits for a running VM to send an SSH greeting.
    ///
    /// - Parameters:
    ///   - machine: The expected identity and address.
    ///   - timeout: The total probe budget in seconds.
    ///   - provisioning: Allow a credential-free exchange for macOS key installation or rotation.
    ///   - expectedBoot: The boot started by this invocation, when available.
    /// - Returns: The service boot identity to revalidate after prompting for a password.
    /// - Throws: An error if Remote Login is disabled, the machine changes, or the deadline expires.
    @discardableResult
    func waitForSSH(_ machine: Machine, timeout: TimeInterval, provisioning: Bool = false,
                    expectedBoot: UUID? = nil) throws -> UUID? {
        guard machine.account?.remoteLogin != false else { throw Failure("Remote Login is disabled.") }
        let deadline = DispatchTime.now() + timeout
        var last = SSHProbeIssue.connection
        var expected = expectedBoot
        var operatorBoot: UUID?
        while true {
            let remaining = DispatchTime.now()
            guard remaining < deadline else { break }
            let milliseconds = max(1, min(10_000, Int((deadline.uptimeNanoseconds - remaining.uptimeNanoseconds) / 1_000_000)))
            if let boot = operatorBoot {
                let received: Bool
                do {
                    try localGreeting(machine.ip, min(deadline, remaining + 10))
                    received = true
                } catch let issue as SSHProbeIssue {
                    if issue == .denied {
                        guard provisioning, machine.guest == .macos else { throw Failure(SSHProbeIssue.bothDenied) }
                        try waitForProvisioningExchange(machine, boot: boot, deadline: deadline)
                        return boot
                    }
                    last = issue
                    received = false
                    let now = DispatchTime.now()
                    guard now < deadline else { break }
                    Thread.sleep(forTimeInterval: min(2, Double(deadline.uptimeNanoseconds - now.uptimeNanoseconds) / 1e9))
                }
                guard DispatchTime.now() < deadline else { break }
                let current = try send(Request(command: .inspect, name: machine.name), deadline: deadline)
                try validateBoot(current, machine: machine, boot: boot)
                if received { return boot }
            } else {
                let response = try send(greetingRequest(machine, milliseconds: milliseconds), deadline: deadline + 1)
                if let expected, response.bootID != expected {
                    throw Failure("The guest stopped or changed while waiting for SSH.")
                }
                expected = response.bootID
                guard let issue = try greetingIssue(response, machine: machine) else { return response.bootID }
                if issue == .denied {
                    operatorBoot = try fallbackBoot(response)
                    message("macOS denied spookd Local Network access. Checking the SSH greeting from spook.", .warning)
                } else {
                    last = issue
                }
            }
        }
        throw Failure("No SSH greeting at reserved address \(machine.ip) within \(Int(timeout)) seconds. \(last.explanation) Check Remote Login and the DHCP lease for \(machine.mac). Retry with spook wait \(machine.name).")
    }
}
