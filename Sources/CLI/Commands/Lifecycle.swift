import Foundation

extension CLI {
    /// A successful start confirms the VM boot request, never in-guest readiness.
    func startMachine(_ name: String, piped passwordFromInput: Bool = false, restart: Bool = false,
                      force: Bool = false, volumes: [String] = [], share: String? = nil, expected: UUID? = nil) throws {
        if restart && dryRun { return try result("Would restart " + name) }
        let status = try inspect(name)
        guard status.state != "unavailable" else { throw Failure(status.lastError ?? "VM storage is unavailable.") }
        if restart && status.state != "stopped" {
            guard status.machine.ephemeral != true else { throw Failure("Restart would delete this ephemeral VM.") }
            try shutdown(name, force: force)
        }
        var request = Request(command: .run, name: name, expectedInstance: expected)
        request.volumes = volumes.isEmpty ? nil : volumes
        request.share = share.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().standardizedFileURL.path }
        if status.machine.firstBoot {
            guard !noInput || passwordFromInput else { throw Failure("Supply --password-stdin on first boot.") }
            request.password = try readPassword(passwordFromInput)
        } else if passwordFromInput {
            throw Failure("--password-stdin is only valid for the first macOS boot.")
        }
        try result(send(request).message)
    }

    /// Applies a lifecycle action, requiring confirmation before removal and honoring preview mode.
    func controlMachine(_ command: Request.Command, _ name: String, force: Bool = false, expected: UUID? = nil) throws {
        if dryRun { return try result("Would " + command.rawValue + " " + name) }
        if command == .suspend {
            diagnostics?("Warning: Disk suspend can stop the VM unexpectedly and lose unsaved work. Test only on disposable guests.")
        }
        if command == .stop {
            let outcome = try shutdown(name, force: force, expected: expected)
            if asJSON { try result(outcome) }
            return
        }
        var request = Request(command: command, name: name, force: force, expectedInstance: expected)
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
    ///   - timeout: How many seconds to wait for a graceful stop.
    /// - Throws: A service error, guest failure, or timeout. The CLI never escalates a timed-out request automatically.
    /// - Returns: The confirmed stop or removal message for machine-readable output.
    @discardableResult
    func shutdown(_ name: String, force: Bool, timeout: Int = 120, expected: UUID? = nil) throws -> String {
        let reply = try send(Request(command: .stop, name: name, force: force, expectedInstance: expected))
        if !asJSON { message(reply.message, force ? .stopped : .progress) }
        if force { return reply.message.hasSuffix(".") ? String(reply.message.dropLast()) : reply.message }
        let deadline = DispatchTime.now() + .seconds(timeout)
        repeat {
            let machines = try send(Request(command: .ps)).machines
            guard let status = machines.first(where: { $0.machine.name == name && (expected == nil || $0.machine.instanceID == expected) }) else {
                if !asJSON { message("Removed \(name).") }
                return "Removed \(name)"
            }
            if status.state == "stopped" {
                if let error = status.lastError { throw Failure(error) }
                if !asJSON { message("Stopped \(name).", .stopped) }
                return "Stopped \(name)"
            }
            if DispatchTime.now() >= deadline {
                let hint = status.machine.guest == .macos
                    ? " Check the guest for a shutdown confirmation dialog." : ""
                throw Failure("Shutdown of \(name) was not confirmed within \(timeout) seconds. No power cut attempted." + hint)
            }
            sleep(1)
        } while true
    }
}
