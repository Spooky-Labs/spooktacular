import Foundation

extension CLI {
    func startMachine(_ name: String, wait requested: Bool, setupPath: String?, seconds: Int?,
                      piped passwordFromInput: Bool = false, restart: Bool = false,
                      force: Bool = false, viaSSH: Bool = false) throws {
        guard !(force && viaSSH) else { throw Failure("Choose --ssh or --force.") }
        let timeout = try settings.timeout(seconds)
        let setup = try setupPath.map { try FileHandle(forReadingFrom: URL(fileURLWithPath: $0)) }
        let wait = requested || setup != nil
        if dryRun { return try result("Would restart " + name) }
        if viaSSH && noInput { throw Failure("Guest sudo may require input. Use native shutdown.") }
        let status = try inspect(name)
        if wait && status.machine.account?.remoteLogin == false { throw Failure("Remote Login is disabled.") }
        if setup != nil && status.machine.firstBoot && status.machine.account?.keys.isEmpty != false {
            throw Failure("First-boot setup requires an SSH public key. Create the VM with --ssh-key.")
        }
        if restart && status.state != "stopped" {
            guard status.machine.ephemeral != true else { throw Failure("Restart would delete this ephemeral VM.") }
            try shutdown(name, force: force, viaSSH: viaSSH)
        }
        var request = Request(command: .run, name: name)
        if status.machine.firstBoot {
            guard !noInput || passwordFromInput else { throw Failure("Supply --password-stdin on first boot.") }
            let secret = try readPassword(passwordFromInput)
            if status.machine.account?.keys.isEmpty == false && secret.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) {
                throw Failure("SSH provisioning requires a printable password.")
            }
            request.password = secret
        } else if passwordFromInput {
            throw Failure("--password-stdin is only valid for the first macOS boot.")
        }
        let response = try send(request)
        if !asJSON { message(response.message) }
        if let secret = request.password, status.machine.account?.keys.isEmpty == false {
            try waitForSSH(status.machine, timeout: timeout)
            try authorize(status.machine, secret)
            if !asJSON { message("Installed SSH public keys.") }
        } else if wait {
            try waitForSSH(status.machine, timeout: timeout)
            if !asJSON { message("Guest SSH port is reachable.") }
        }
        if let setup { try setupScript(setup, status.machine) }
        if asJSON { try result(response.message) }
    }

    func controlMachine(_ command: Request.Command, _ name: String, force: Bool = false, viaSSH: Bool = false) throws {
        guard !(force && viaSSH) else { throw Failure("Choose --ssh or --force.") }
        if dryRun { return try result("Would " + command.rawValue + " " + name) }
        var request = Request(command: command, name: name, force: force)
        if command == .stop {
            if viaSSH && noInput { throw Failure("Guest sudo may require input. Use native shutdown.") }
            try shutdown(name, force: force, viaSSH: viaSSH)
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

    func shutdown(_ name: String, force: Bool, viaSSH: Bool) throws {
        if viaSSH {
            let guest = try inspect(name)
            guard guest.machine.guest == .macos else { throw Failure("--ssh shutdown requires a macOS guest.") }
            try connect(guest, ["/usr/bin/sudo", "/sbin/shutdown", "-h", "now"], true)
        } else {
            let reply = try send(Request(command: .stop, name: name, force: force))
            if !asJSON { message(reply.message, force ? .stopped : .progress) }
            if force { return }
        }
        let deadline = Date().addingTimeInterval(120)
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
            sleep(1)
        } while Date() < deadline
        throw Failure("Shutdown timed out. No power cut attempted. Try --ssh for macOS or --force to cut power.")
    }
}
