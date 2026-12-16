import Foundation

extension CLI {
    func addAccount(_ options: Spook.Add) throws {
        let name = options.name, user = options.user
        guard options.passwordStdin, validIdentifier(user) else { throw Failure("Supply --password-stdin and a valid username.") }
        let status = try inspect(name)
        guard status.state == "running" else { throw Failure("Start the guest first.") }
        try createAccount(status.machine, user, readPassword(true), readPassword(true))
        try result("Created standard account \(user) on \(status.machine.name).")
    }

    func waitOrProvision(_ name: String, seconds: Int?, provision: Bool = false, piped: Bool = false) throws {
        let timeout = try settings.timeout(seconds)
        if noInput && provision && !piped { throw Failure("Supply --password-stdin.") }
        let machine = try inspect(name).machine
        try waitForSSH(machine, timeout: timeout)
        if provision {
            try authorize(machine, try readPassword(piped))
            try result("Installed SSH public keys.")
        } else { try result("Guest SSH port is reachable.") }
    }
}
