import Foundation

extension CLI {
    func addAccount(_ args: inout Arguments) throws {
        guard try args.next() == "add" else { throw Failure("Use spook account add NAME --user USER --password-stdin.") }
        let name = try args.next()
        guard let user = try args.option("--user"), args.flag("--password-stdin") else {
            throw Failure("Supply --user and pipe the admin and new passwords on separate lines with --password-stdin.")
        }
        try args.end()
        let status = try inspect(name)
        guard status.state == "running" else { throw Failure("Start the guest first.") }
        try createAccount(status.machine, user, readPassword(true), readPassword(true))
        message("Created standard account \(user) on \(status.machine.name).")
    }

    func waitOrProvision(_ command: String, _ args: inout Arguments) throws {
        let name = try args.next()
        let timeout = try args.timeout()
        let piped = command == "provision" && args.flag("--password-stdin")
        try args.end()
        let machine = try inspect(name).machine
        try waitForSSH(machine, timeout: timeout)
        if command == "provision" {
            try authorize(machine, try readPassword(piped))
            message("Installed SSH public keys.")
        } else { message("Guest SSH port is reachable.") }
    }
}
