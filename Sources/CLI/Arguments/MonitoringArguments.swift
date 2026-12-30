import ArgumentParser

extension Spook {
    /// List active VMs.
    struct Ps: AsyncParsableCommand {
        /// Parser settings and help for the `ps` command.
        static let configuration = CommandConfiguration(
            commandName: "ps", abstract: "List active VMs.")
        /// Include stopped guests.
        @Flag(name: .shortAndLong, help: "Include stopped guests.") var all = false
        /// Refresh continuously. JSON writes one array per line.
        @Flag(help: "Refresh continuously. JSON writes one array per line.") var watch = false
        /// Refresh interval in seconds (0.25–3600).
        @Option(help: "Refresh interval in seconds (0.25–3600).") var interval: Double = 2
    }

    /// Monitor guests interactively. Arrow keys select, Return shows the IP, q quits.
    struct Top: AsyncParsableCommand {
        /// Parser settings and help for the `top` command.
        static let configuration = CommandConfiguration(
            commandName: "top", abstract: "Monitor guests interactively. Arrow keys select, Return shows the IP, q quits.")
        /// Refresh interval in seconds (0.25–3600).
        @Option(help: "Refresh interval in seconds (0.25–3600).") var interval: Double = 2
    }

    /// Show host load, VM allocations and uptime.
    struct Stats: AsyncParsableCommand {
        /// Parser settings and help for the `stats` command.
        static let configuration = CommandConfiguration(
            commandName: "stats", abstract: "Show host load, VM allocations and uptime.")
        /// Refresh continuously.
        @Flag(help: "Refresh continuously.") var watch = false
        /// Refresh interval in seconds (0.25–3600).
        @Option(help: "Refresh interval in seconds (0.25–3600).") var interval: Double = 2
    }

    /// Show guest configuration and state as JSON.
    struct Inspect: ParsableCommand {
        /// Parser settings and help for the `inspect` command.
        static let configuration = CommandConfiguration(
            commandName: "inspect", abstract: "Show guest configuration and state as JSON.")
        /// VM name.
        @Argument(help: "VM name.", completion: .machines) var name: String
    }

    /// Print the reserved IPv4 address, if one exists.
    struct Ip: ParsableCommand {
        /// Parser settings and help for the `ip` command.
        static let configuration = CommandConfiguration(
            commandName: "ip", abstract: "Print the reserved IPv4 address, if one exists.")
        /// VM name.
        @Argument(help: "VM name.", completion: .machines) var name: String
    }

    /// Read the daemon’s lifecycle log for a VM.
    struct Logs: AsyncParsableCommand {
        /// Parser settings and help for the `logs` command.
        static let configuration = CommandConfiguration(
            commandName: "logs", abstract: "Read the daemon’s lifecycle log for a VM.")
        /// VM name.
        @Argument(help: "VM name.", completion: .machines) var name: String
        /// Restrict history, for example 30m, 1h or 2d.
        @Option(help: "Restrict history, for example 30m, 1h or 2d.") var since: String?
        /// Follow new events.
        @Flag(name: .shortAndLong, help: "Follow new events.") var follow = false
    }

    /// Stream daemon lifecycle events.
    struct Events: AsyncParsableCommand {
        /// Parser settings and help for the `events` command.
        static let configuration = CommandConfiguration(
            commandName: "events", abstract: "Stream daemon lifecycle events.")
        /// Restrict history, for example 30m, 1h or 2d.
        @Option(help: "Restrict history, for example 30m, 1h or 2d.") var since: String?
        /// Follow new events.
        @Flag(name: .shortAndLong, help: "Follow new events.") var follow = false
        /// Print the recent history and exit.
        @Flag(help: "Print the recent history and exit.") var once = false
    }
}
