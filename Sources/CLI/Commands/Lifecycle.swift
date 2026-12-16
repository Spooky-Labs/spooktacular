import Foundation

extension CLI {
    func startMachine(_ command: String, _ args: inout Arguments) throws {
        let name = try args.next()
        let setup = try args.option("--setup").map { try FileHandle(forReadingFrom: URL(fileURLWithPath: $0)) }
        let wait = args.flag("--wait") || setup != nil
        let timeout = try args.timeout()
        let passwordFromInput = command == "run" && args.flag("--password-stdin")
        let force = command == "restart" && args.flag("--force")
        let viaSSH = command == "restart" && !force && args.flag("--ssh")
        try args.end()
        let status = try inspect(name)
        if wait && status.machine.account?.remoteLogin == false { throw Failure("Remote Login is disabled.") }
        if setup != nil && status.machine.firstBoot && status.machine.account?.keys.isEmpty != false {
            throw Failure("First-boot setup requires an SSH public key. Create the VM with --ssh-key.")
        }
        if command == "restart" && status.state != "stopped" {
            guard status.machine.ephemeral != true else { throw Failure("Restart would delete this ephemeral VM.") }
            try shutdown(name, force: force, viaSSH: viaSSH)
        }
        var request = Request(command: .run, name: name)
        if status.machine.firstBoot {
            let secret = try readPassword(passwordFromInput)
            if status.machine.account?.keys.isEmpty == false && secret.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) {
                throw Failure("SSH provisioning requires a printable password.")
            }
            request.password = secret
        } else if passwordFromInput {
            throw Failure("--password-stdin is only valid for the first macOS boot.")
        }
        message(try send(request).message)
        if let secret = request.password, status.machine.account?.keys.isEmpty == false {
            try waitForSSH(status.machine, timeout: timeout)
            try authorize(status.machine, secret)
            message("Installed SSH public keys.")
        } else if wait {
            try waitForSSH(status.machine, timeout: timeout)
            message("Guest SSH port is reachable.")
        }
        if let setup { try setupScript(setup, status.machine) }
    }

    func controlMachine(_ command: String, _ args: inout Arguments) throws {
        let name = try args.next()
        var request = Request(command: Request.Command(rawValue: command)!, name: name)
        if command == "stop" {
            let force = args.flag("--force")
            let viaSSH = !force && args.flag("--ssh")
            try args.end()
            try shutdown(name, force: force, viaSSH: viaSSH)
            return
        }
        if command == "rm" {
            request.force = args.flag("--yes")
            try args.end()
            if !request.force {
                message("Permanently delete \(name), its disk and its snapshots? Type the machine name to confirm.", .warning)
                guard isatty(STDIN_FILENO) == 1, readLine() == name else { throw Failure("Removal cancelled.") }
                request.force = true
            }
        }
        try args.end()
        message(try send(request).message, command == "pause" ? .warning : .success)
    }

    func shutdown(_ name: String, force: Bool, viaSSH: Bool) throws {
        if viaSSH {
            let guest = try inspect(name)
            guard guest.machine.guest == .macos else { throw Failure("--ssh shutdown requires a macOS guest.") }
            try connect(guest, ["/usr/bin/sudo", "/sbin/shutdown", "-h", "now"], true)
        } else {
            message(try send(Request(command: .stop, name: name, force: force)).message, force ? .stopped : .progress)
            if force { return }
        }
        let deadline = Date().addingTimeInterval(120)
        repeat {
            let machines = try send(Request(command: .ps)).machines
            guard let status = machines.first(where: { $0.machine.name == name }) else {
                message("Removed \(name).")
                return
            }
            if status.state == "stopped" {
                if let error = status.lastError { throw Failure(error) }
                message("Stopped \(name).", .stopped)
                return
            }
            sleep(1)
        } while Date() < deadline
        throw Failure("Shutdown timed out. No power cut attempted. Try --ssh for macOS or --force to cut power.")
    }
}
