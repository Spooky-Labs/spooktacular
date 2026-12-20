import Foundation

extension CLI {
    /// Starts a stopped VM or waits for an active VM to shut down before restarting it.
    ///
    /// - Parameters:
    ///   - name: The saved VM name.
    ///   - requested: Whether to wait for an SSH greeting.
    ///   - authenticated: Schedule a verified SSH login to this boot instead of a greeting.
    ///   - setupPath: An optional script to stream over authenticated SSH after startup.
    ///   - seconds: The SSH readiness deadline in seconds, overriding saved settings.
    ///   - passwordFromInput: Whether to read the first-boot password from a pipe.
    ///   - restart: Whether to shut down an active VM first.
    ///   - force: Whether the operator explicitly requested an immediate power-off.
    ///   - viaSSH: Whether to request a shutdown inside macOS using SSH.
    ///   - volumes: Exclusive independent disks for this boot only.
    ///   - firstKeys: Public key files to install during initial provisioning.
    ///   - sudoStdin: Read the shutdown password from stdin on SSH restart.
    ///   - share: A directory to expose read-only over VirtioFS.
    /// - Throws: A setup, validation, or lifecycle error. A later SSH failure can leave the VM running.
    mutating func startMachine(_ name: String, wait requested: Bool, setupPath: String?, seconds: Int?,
                      piped passwordFromInput: Bool = false, restart: Bool = false,
                      force: Bool = false, viaSSH: Bool = false, volumes: [String] = [], share: String? = nil,
                      firstKeys: [String] = [], sudoStdin: Bool = false, authenticated: Bool = false) throws {
        guard !(requested && authenticated) else { throw Failure("Choose --wait or --wait-authenticated.", code: 2) }
        if authenticated && (!firstKeys.isEmpty || passwordFromInput) {
            throw Failure("Provision the guest before using --wait-authenticated.", code: 2)
        }
        guard !(force && viaSSH) else { throw Failure("Choose --ssh or --force.") }
        let timeout = try settings.timeout(seconds)
        let setup = try setupPath.map { try FileHandle(forReadingFrom: URL(fileURLWithPath: $0)) }
        let wait = requested || authenticated || setup != nil
        guard !sudoStdin || (restart && viaSSH) else { throw Failure("--password-stdin requires restart --ssh.", code: 2) }
        if dryRun { return try result((restart ? "Would restart " : "Would start ") + name) }
        if viaSSH && noInput && !sudoStdin { throw Failure("Use --ssh --password-stdin for unattended guest shutdown.") }
        let status = try inspect(name)
        guard status.state != "unavailable" else { throw Failure(status.lastError ?? "VM storage is unavailable.") }
        if authenticated && status.machine.firstBoot {
            throw Failure("Complete first boot and verify the guest host key before using --wait-authenticated.", code: 2)
        }
        if wait && status.machine.account?.remoteLogin == false { throw Failure("Remote Login is disabled.") }
        guard firstKeys.isEmpty || (status.machine.firstBoot && status.machine.account?.remoteLogin != false) else {
            throw Failure("run --ssh-key requires first macOS boot with Remote Login. Use spook provision for a running Mac.")
        }
        let keys = try (status.machine.account?.keys ?? []) + firstKeys.map(publicKey)
        if setup != nil && status.machine.firstBoot && keys.isEmpty {
            if status.machine.account?.offlineKeys == true {
                throw Failure("Use create --user-data with offline keys or verify the host key before running setup over SSH.")
            }
            throw Failure("First-boot setup requires an SSH public key. Create the VM with --ssh-key.")
        }
        if sudoStdin && status.state == "stopped" {
            throw Failure("This VM is stopped. Use spook run to start it.")
        }
        if restart && status.state != "stopped" {
            guard status.machine.ephemeral != true else { throw Failure("Restart would delete this ephemeral VM.") }
            try shutdown(name, force: force, viaSSH: viaSSH, sudoStdin: sudoStdin)
        }
        var request = Request(command: volumes.isEmpty && share == nil ? .run : .runAttached, name: name)
        request.volumes = volumes.isEmpty ? nil : volumes
        request.share = share.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().standardizedFileURL.path }
        if status.machine.firstBoot {
            guard !noInput || passwordFromInput else { throw Failure("Supply --password-stdin on first boot.") }
            let secret = try readPassword(passwordFromInput)
            if !keys.isEmpty && secret.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) {
                throw Failure("SSH provisioning requires a printable password.")
            }
            request.password = secret
        } else if passwordFromInput {
            throw Failure("--password-stdin is only valid for the first macOS boot.")
        }
        let response = try send(request)
        if !asJSON { message(response.message) }
        if authenticated {
            let cli = self
            let deadline = ContinuousClock.now + .seconds(timeout)
            pending = {
                do {
                    guard let boot = response.bootID else {
                        throw Failure("Missing startup identity. Update the CLI and service together.")
                    }
                    try await cli.waitForLogin(name, started: (status.machine, boot), deadline: deadline)
                } catch let failure as Failure {
                    throw Failure("Started \(name), but SSH readiness failed. \(failure.localizedDescription) Check spook ps -a before retrying.", code: failure.code)
                }
                try Task.checkCancellation()
                if let setup { try cli.setupScript(setup, status.machine) }
                try cli.result("Verified batch SSH login to \(name).")
            }
            return
        }
        if let secret = request.password, !keys.isEmpty {
            let boot = try waitForSSH(status.machine, timeout: timeout, provisioning: true, expectedBoot: response.bootID)
            try checkSSHGuest(status.machine, boot: boot)
            try authorize(status.machine, keys, secret)
            if !asJSON { message("Installed SSH public keys.") }
        } else if wait {
            try waitForSSH(status.machine, timeout: timeout)
            if !asJSON { message("Guest SSH server responded. Login has not been verified.") }
            if request.password != nil && status.machine.account?.offlineKeys != true {
                message("For unattended login on a trusted network, run spook provision \(name) --ssh-key FILE --password-stdin.", .progress)
            }
        }
        if let setup { try setupScript(setup, status.machine) }
        if asJSON { try result(response.message) }
    }

    /// Applies a lifecycle action, requiring confirmation before removal and honoring preview mode.
    func controlMachine(_ command: Request.Command, _ name: String, force: Bool = false, viaSSH: Bool = false, sudoStdin: Bool = false) throws {
        guard !(force && viaSSH) else { throw Failure("Choose --ssh or --force.") }
        guard !sudoStdin || viaSSH else { throw Failure("--password-stdin requires stop --ssh.", code: 2) }
        if dryRun { return try result("Would " + command.rawValue + " " + name) }
        var request = Request(command: command, name: name, force: force)
        if command == .stop {
            if viaSSH && noInput && !sudoStdin { throw Failure("Use --ssh --password-stdin for unattended guest shutdown.") }
            try shutdown(name, force: force, viaSSH: viaSSH, sudoStdin: sudoStdin)
            if asJSON { try result("Stopped " + name) }
            return
        }
        if command == .rm && !force {
            guard !quiet && !noInput && !asJSON && isatty(STDIN_FILENO) == 1 else { throw Failure("Confirm removal with --yes.") }
            message("Permanently delete " + name + ", its disk and its snapshots? Type the machine name to confirm.", .warning)
            guard readLine() == name else { throw Failure("Removal cancelled.") }
            request.force = true
        }
        try result(send(request).message)
    }

    /// Requests shutdown and waits for the service to confirm the result.
    ///
    /// - Parameters:
    ///   - name: The target VM.
    ///   - force: Cut power immediately. This can discard unsaved work.
    ///   - viaSSH: Run the guest's shutdown command over SSH instead of requesting a native stop.
    ///   - sudoStdin: Read one password for sudo after checking the running guest.
    ///   - timeout: How many seconds to wait for a graceful stop.
    /// - Throws: A service error, guest failure, or timeout. The CLI never escalates a timed-out request automatically.
    func shutdown(_ name: String, force: Bool, viaSSH: Bool, sudoStdin: Bool = false, timeout: Int = 120) throws {
        if viaSSH {
            let guest = try inspect(name)
            guard guest.machine.guest == .macos else { throw Failure("--ssh shutdown requires a macOS guest.") }
            if sudoStdin {
                guard guest.state == "running" else { throw Failure("Start or resume the guest before SSH shutdown.") }
                let secret = try readPassword(true)
                try checkSSHGuest(guest.machine)
                try shutdownWithPassword(guest.machine, secret)
            } else {
                try connect(guest, ["/usr/bin/sudo", "/sbin/shutdown", "-h", "now"], true)
            }
        } else {
            let reply = try send(Request(command: .stop, name: name, force: force))
            if !asJSON { message(reply.message, force ? .stopped : .progress) }
            if force { return }
        }
        let deadline = DispatchTime.now() + .seconds(timeout)
        repeat {
            let machines = try send(Request(command: .ps)).machines
            guard let status = machines.first(where: { $0.machine.name == name }) else {
                if !asJSON { message("Removed \(name).") }
                return
            }
            if status.state == "stopped" {
                if let error = status.lastError { throw Failure(error) }
                if !asJSON { message("Stopped \(name).", .stopped) }
                return
            }
            if DispatchTime.now() >= deadline {
                let hint = !viaSSH && status.machine.guest == .macos
                    ? " Check the guest for a shutdown confirmation dialog." : (viaSSH ? " Verify SSH trust, login and guest sudo access." : "")
                throw Failure("Shutdown of \(name) was not confirmed within \(timeout) seconds. No power cut attempted." + hint)
            }
            sleep(1)
        } while true
    }
}
