import ArgumentParser

extension Spook {
    /// Manage VM directories on dedicated APFS volumes.
    struct Storage: ParsableCommand {
        /// Subcommands that operate on VM registrations.
        static let configuration = CommandConfiguration(commandName: "storage", abstract: "Manage independent VM storage on mounted APFS volumes.",
            subcommands: [StorageAttach.self, StorageDetach.self, StorageMove.self])
    }

    /// Register a previously provisioned VM on this host.
    struct StorageAttach: ParsableCommand {
        /// Parser settings for registration.
        static let configuration = CommandConfiguration(commandName: "attach", abstract: "Register an existing VM from a trusted APFS volume.")
        /// Expected VM name on the volume.
        @Argument var name: String
        /// Mounted APFS volume.
        @Option(help: "Mount point under /Volumes.", completion: .directory) var storage: String
    }

    /// Remove only the local registration of a stopped VM.
    struct StorageDetach: ParsableCommand {
        /// Parser settings for detaching.
        static let configuration = CommandConfiguration(commandName: "detach", abstract: "Forget a stopped VM without deleting its files or unmounting the disk.")
        /// VM to unregister.
        @Argument(completion: .machines) var name: String
        /// Confirm registration removal.
        @Flag var yes = false
    }

    /// Transfer an existing library VM and its history to a dedicated volume.
    struct StorageMove: ParsableCommand {
        /// Parser settings for migration.
        static let configuration = CommandConfiguration(commandName: "move", abstract: "Move a stopped library VM to a dedicated APFS volume.")
        /// VM to move.
        @Argument(completion: .machines) var name: String
        /// Mounted APFS volume.
        @Option(help: "Mount point under /Volumes.", completion: .directory) var storage: String
        /// Confirm migration.
        @Flag var yes = false
    }

    /// Manage independent ASIF disks.
    struct Volume: ParsableCommand {
        /// Parser configuration.
        static let configuration = CommandConfiguration(commandName: "volume", abstract: "Manage independent ASIF disks.", subcommands: [VolumeCreate.self, VolumeList.self, VolumeRemove.self])
    }

    /// Create an unformatted ASIF disk.
    struct VolumeCreate: ParsableCommand {
        /// Parser configuration.
        static let configuration = CommandConfiguration(commandName: "create", abstract: "Create an unformatted ASIF disk.")
        /// Volume name.
        @Argument(help: "Volume name.") var name: String
        /// Virtual capacity in whole GiB, e.g. 16G.
        @Option(help: "Virtual capacity in whole GiB, e.g. 16G.") var size: String
    }

    /// Show persistent data volumes.
    struct VolumeList: ParsableCommand {
        /// Parser configuration.
        static let configuration = CommandConfiguration(commandName: "list", abstract: "Show persistent data volumes.")
    }

    /// Delete an unused data volume.
    struct VolumeRemove: ParsableCommand {
        /// Parser configuration.
        static let configuration = CommandConfiguration(commandName: "rm", abstract: "Delete an unused data volume.")
        /// Volume name.
        @Argument(help: "Volume name.") var name: String
        /// Confirm deletion.
        @Flag(help: "Confirm deletion.") var yes: Bool = false
    }

    /// Inspect guest disk layers.
    struct Disk: ParsableCommand {
        /// Parser configuration.
        static let configuration = CommandConfiguration(commandName: "disk", abstract: "Inspect guest disk layers.", subcommands: [DiskInspect.self])
    }

    /// Validate and list the boot chain of a stopped VM.
    struct DiskInspect: ParsableCommand {
        /// Parser configuration.
        static let configuration = CommandConfiguration(commandName: "inspect", abstract: "Validate and list the boot chain of a stopped VM.")
        /// Stopped VM name.
        @Argument(help: "Stopped VM name.") var name: String
    }
}
