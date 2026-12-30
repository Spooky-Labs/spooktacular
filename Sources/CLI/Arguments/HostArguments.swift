import ArgumentParser

extension Spook {
    /// Show host capabilities and the service status.
    struct Info: ParsableCommand {
        /// Parser settings and help for the `info` command.
        static let configuration = CommandConfiguration(
            commandName: "info", abstract: "Show host capabilities and the service status.")
    }

    /// Diagnose the host, service, entitlements, storage and network MTU.
    struct Doctor: ParsableCommand {
        /// Parser settings and help for the `doctor` command.
        static let configuration = CommandConfiguration(
            commandName: "doctor", abstract: "Diagnose the host, service, entitlements and storage.")
        /// Fail if the service cannot be detached for an upgrade.
        @Flag(help: "Check for active guests, pending work and installer maintenance without stopping the service.")
        var upgrade = false
        /// Optionally check whether spookd can read an existing dedicated directory.
        @Option(help: "Check the APFS mount, volume identity, private folder and service read access.")
        var storage: String?
    }

    /// Manage in-progress guest installations.
    struct Install: ParsableCommand {
        /// Commands for an active installation.
        static let configuration = CommandConfiguration(commandName: "install",
            abstract: "Manage a guest installation.", subcommands: [InstallCancel.self])
    }

    /// Request cancellation without deleting any completed VM.
    struct InstallCancel: ParsableCommand {
        /// Cancellation command help.
        static let configuration = CommandConfiguration(commandName: "cancel",
            abstract: "Request cancellation of an active install or import by VM name.")
        /// Target of the current create operation.
        @Argument(help: "VM name.") var name: String
    }

    /// Manage the local daemon.
    struct Service: ParsableCommand {
        /// Parser settings and help for the `service` command.
        static let configuration = CommandConfiguration(
            commandName: "service", abstract: "Manage the local daemon.",
            subcommands: [StatusCommand.self])
    }

    /// Check the local daemon.
    struct StatusCommand: ParsableCommand {
        /// Parser settings and help for the `status` command.
        static let configuration = CommandConfiguration(
            commandName: "status", abstract: "Check the local daemon.")
    }

    /// Show guest network settings.
    struct Network: ParsableCommand {
        /// Parser settings and help for the `network` command.
        static let configuration = CommandConfiguration(
            commandName: "network", abstract: "Show guest network settings.",
            subcommands: [NetworkList.self, NetworkSet.self])
    }

    struct NetworkSet: ParsableCommand {
        static let configuration = CommandConfiguration(commandName: "set", abstract: "Change a stopped library VM's network.")
        @Argument(help: "VM name.") var name: String
        @Option(help: "Choose shared, restricted, dual, host-only, private, or none.") var network: String
        @Option(help: "Guest IPv4 reservation.") var networkAddress: String?
        @Option(help: "Host JSON policy for restricted mode.") var networkPolicy: String?
        @Option(help: "Name of a local private network.") var networkGroup: String?
    }

    /// List network modes, attachments and address reservations.
    struct NetworkList: ParsableCommand {
        /// Parser settings and help for the `list` command.
        static let configuration = CommandConfiguration(
            commandName: "list", abstract: "List network modes, attachments and address reservations.")
    }

    /// Set defaults and named profiles.
    struct Config: ParsableCommand {
        /// Parser settings and help for the `config` command.
        static let configuration = CommandConfiguration(
            commandName: "config", abstract: "Set defaults and named profiles.",
            subcommands: [ConfigList.self, SetOption.self, Unset.self])
    }

    /// Print saved settings and defaults.
    struct ConfigList: ParsableCommand {
        /// Parser settings and help for the `list` command.
        static let configuration = CommandConfiguration(
            commandName: "list", abstract: "Print saved settings and defaults.")
    }

    /// Sets a CPU, memory, disk or user default or profile value, or the library path.
    struct SetOption: ParsableCommand {
        /// Parser settings and help for the `set` command.
        static let configuration = CommandConfiguration(
            commandName: "set", abstract: "Set defaults.cpus, defaults.memory, defaults.disk, defaults.user, profiles.NAME.KEY or storage.path.")
        /// The configuration path to change.
        @Argument var key: String
        /// The value to store for the selected key.
        @Argument var value: String
    }

    /// Remove a saved option.
    struct Unset: ParsableCommand {
        /// Parser settings and help for the `unset` command.
        static let configuration = CommandConfiguration(
            commandName: "unset", abstract: "Remove a saved option.")
        /// The configuration path to change.
        @Argument var key: String
    }

    /// Inspect and clean up VM storage.
    struct System: ParsableCommand {
        /// Parser settings and help for the `system` command.
        static let configuration = CommandConfiguration(
            commandName: "system", abstract: "Inspect and clean up VM storage.",
            subcommands: [Df.self, Prune.self])
    }

    /// Show logical file sizes and allocated blocks by category.
    struct Df: ParsableCommand {
        /// Parser settings and help for the `df` command.
        static let configuration = CommandConfiguration(
            commandName: "df", abstract: "Show logical file sizes and allocated blocks by category.")
    }

    /// Preview unused restore images. Supply --yes to remove them.
    struct Prune: ParsableCommand {
        /// Parser settings and help for the `prune` command.
        static let configuration = CommandConfiguration(
            commandName: "prune", abstract: "Preview unused restore images. Supply --yes to remove them.")
        /// Confirm deletion or replacement.
        @Flag(help: "Confirm deletion or replacement.") var yes = false
    }
}
