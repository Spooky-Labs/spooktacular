import Foundation

extension CLI {
    /// Creates a standard account in a running Mac from separate administrator and new-user password lines.
    func addAccount(_ options: Spook.Add) throws {
        let name = options.name, user = options.user
        guard options.passwordStdin, validIdentifier(user) else { throw Failure("Supply --password-stdin and a valid username.") }
        let status = try inspect(name)
        guard status.state == "running" else { throw Failure("Start the guest first.") }
        try createAccount(status.machine, user, readPassword(true), readPassword(true))
        try result("Created standard account \(user) on \(status.machine.name).")
    }

    /// Installs login keys using the guest password or rotates the server keys of a prepared clone.
    ///
    /// Explicit key files apply to this invocation. With no files, the CLI retries the keys saved at creation. The CLI checks the machine identity again after reading the password.
    ///
    /// > Warning: Provision only on a trusted network. OpenSSH accepts a new host key on first contact and rejects replacements.
    func provision(_ options: Spook.Provision) throws {
        let timeout = try settings.timeout(options.timeout)
        if noInput && !options.passwordStdin { throw Failure("Supply --password-stdin.") }
        let initial = try send(Request(command: .inspect, name: options.name))
        let machine = try machineStatus(initial).machine
        guard machine.guest == .macos else { throw Failure("SSH key provisioning requires a macOS guest.") }
        if options.rotateHostKeys {
            guard options.keys.isEmpty, machine.templateInstanceID != nil else {
                throw Failure("Use --rotate-host-keys alone on a new clone of a provisioned Mac. A fresh template uses --ssh-key instead.")
            }
            let boot = try waitForSSH(machine, timeout: timeout, provisioning: true, expectedBoot: initial.bootID)
            let secret = try readPassword(options.passwordStdin)
            try checkSSHGuest(machine, boot: boot)
            try rotateKeys(machine, secret)
            return try result("Rotated the clone's SSH host keys. Verify login with spook exec \(machine.name) -- sw_vers.")
        }
        let keys = options.keys.isEmpty ? (machine.account?.keys ?? []) : try options.keys.map(publicKey)
        guard !keys.isEmpty else {
            throw Failure("No saved SSH keys. Supply a public key with spook provision \(machine.name) --ssh-key FILE.")
        }
        let boot = try waitForSSH(machine, timeout: timeout, provisioning: true, expectedBoot: initial.bootID)
        message("Provisioning accepts the first SSH host key for \(machine.hostAlias). Use a trusted network.", .warning)
        let password = try readPassword(options.passwordStdin)
        try checkSSHGuest(machine, boot: boot)
        try authorize(machine, keys, password)
        try result("Installed SSH public keys.")
    }
}
