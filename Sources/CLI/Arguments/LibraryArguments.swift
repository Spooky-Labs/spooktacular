import ArgumentParser

extension Spook {
    /// Manage cached restore images.
    struct Image: ParsableCommand {
        /// Parser settings and help for the `image` command.
        static let configuration = CommandConfiguration(
            commandName: "image", abstract: "Manage cached restore images.",
            subcommands: [Pull.self, ImageList.self, ImageRemove.self])
    }

    /// Download and verify the latest compatible macOS image.
    struct Pull: ParsableCommand {
        /// Parser settings and help for the `pull` command.
        static let configuration = CommandConfiguration(
            commandName: "pull", abstract: "Download and verify the latest compatible macOS image.")
    }

    /// List cached IPSWs.
    struct ImageList: ParsableCommand {
        /// Parser settings and help for the `list` command.
        static let configuration = CommandConfiguration(
            commandName: "list", abstract: "List cached IPSWs.")
    }

    /// Remove an unused cached IPSW.
    struct ImageRemove: ParsableCommand {
        /// Parser settings and help for the `rm` command.
        static let configuration = CommandConfiguration(
            commandName: "rm", abstract: "Remove an unused cached IPSW.")
        /// The cached restore image name.
        @Argument(completion: .images) var image: String
        /// Confirm deletion or replacement.
        @Flag(help: "Confirm deletion or replacement.") var yes = false
    }

    /// Manage reusable stopped VM templates.
    struct Template: ParsableCommand {
        /// Parser settings and help for the `template` command.
        static let configuration = CommandConfiguration(
            commandName: "template", abstract: "Manage reusable stopped VM templates.",
            subcommands: [TemplateList.self, TemplateCreate.self, TemplateRemove.self])
    }

    /// List reusable templates.
    struct TemplateList: ParsableCommand {
        /// Parser settings and help for the `list` command.
        static let configuration = CommandConfiguration(
            commandName: "list", abstract: "List reusable templates.")
    }

    /// Capture a stopped VM.
    struct TemplateCreate: ParsableCommand {
        /// Parser settings and help for the `create` command.
        static let configuration = CommandConfiguration(
            commandName: "create", abstract: "Capture a stopped VM.")
        /// The template name in the service catalog.
        @Argument var template: String
        /// The stopped machine to capture.
        @Option(completion: .machines) var from: String
    }

    /// Remove a template.
    struct TemplateRemove: ParsableCommand {
        /// Parser settings and help for the `rm` command.
        static let configuration = CommandConfiguration(
            commandName: "rm", abstract: "Remove a template.")
        /// The template name in the service catalog.
        @Argument(completion: .templates) var template: String
        /// Confirm deletion or replacement.
        @Flag(help: "Confirm deletion or replacement.") var yes = false
    }

    /// Capture and restore offline snapshots.
    struct Snapshot: ParsableCommand {
        /// Parser settings and help for the `snapshot` command.
        static let configuration = CommandConfiguration(
            commandName: "snapshot", abstract: "Capture and restore offline snapshots.",
            subcommands: [SnapshotList.self, SnapshotCreate.self, SnapshotRestore.self, SnapshotRemove.self])
    }

    /// List snapshots for one VM.
    struct SnapshotList: ParsableCommand {
        /// Parser settings and help for the `list` command.
        static let configuration = CommandConfiguration(
            commandName: "list", abstract: "List snapshots for one VM.")
        /// VM name.
        @Argument(help: "VM name.", completion: .machines) var name: String
    }

    /// Capture a stopped guest.
    struct SnapshotCreate: ParsableCommand {
        /// Parser settings and help for the `create` command.
        static let configuration = CommandConfiguration(
            commandName: "create", abstract: "Capture a stopped guest.")
        /// VM name.
        @Argument(help: "VM name.", completion: .machines) var name: String
        /// The snapshot label within the selected machine.
        @Argument var label: String
    }

    /// Replace the current disk and configuration.
    struct SnapshotRestore: ParsableCommand {
        /// Parser settings and help for the `restore` command.
        static let configuration = CommandConfiguration(
            commandName: "restore", abstract: "Replace the current disk and configuration.")
        /// VM name.
        @Argument(help: "VM name.", completion: .machines) var name: String
        /// The snapshot label within the selected machine.
        @Argument(completion: .snapshots) var label: String
        /// Confirm deletion or replacement.
        @Flag(help: "Confirm deletion or replacement.") var yes = false
    }

    /// Permanently remove a snapshot.
    struct SnapshotRemove: ParsableCommand {
        /// Parser settings and help for the `rm` command.
        static let configuration = CommandConfiguration(
            commandName: "rm", abstract: "Permanently remove a snapshot.")
        /// VM name.
        @Argument(help: "VM name.", completion: .machines) var name: String
        /// The snapshot label within the selected machine.
        @Argument(completion: .snapshots) var label: String
        /// Confirm deletion or replacement.
        @Flag(help: "Confirm deletion or replacement.") var yes = false
    }
}
