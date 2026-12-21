import ArgumentParser

extension Spook {
    /// Guest resources, login and retention shared by create and environment run.
    struct CreationOptions: ParsableArguments {
        /// Local macOS restore image.
        @Option(help: "Local macOS restore image.", completion: .file(extensions: ["ipsw"])) var ipsw: String?
        /// Virtual CPU count.
        @Option(help: "Virtual CPU count.") var cpus: Int?
        /// Memory in GiB, e.g. 8G.
        @Option(help: "Memory in GiB, e.g. 8G.") var memory: String?
        /// Virtual disk size, e.g. 64G.
        @Option(help: "Virtual disk size, e.g. 64G.") var disk: String?
        /// Guest login name.
        @Option(help: "Guest login name.") var user: String?
        /// Public key file for --offline-keys. Repeat for multiple keys.
        @Option(name: .customLong("ssh-key"), help: "Public key file for --offline-keys. Repeat for multiple keys.", completion: .file()) var keys: [String] = []
        /// Place public keys directly on the unbooted guest disk.
        @Flag(help: "Install --ssh-key files before boot on fresh macOS (requires host sudo).") var offlineKeys = false
        /// Disable guest SSH.
        @Flag(help: "Disable guest SSH.") var noRemoteLogin = false
        /// Delete the guest after shutdown.
        @Flag(help: "Delete the guest after shutdown.") var ephemeral = false
    }

    /// Disk attachments, shared directory and first-boot input.
    struct BootOptions: ParsableArguments {
        /// Persistent data volumes attached for this boot.
        @Option(help: "Attach a named data disk for this boot. Repeatable.") var volume: [String] = []
        /// Read-only installation directory.
        @Option(help: "Share a host directory read-only for this boot.", completion: .directory) var share: String?
        /// Read passwords from a pipe.
        @Flag(help: "Read passwords from a pipe.") var passwordStdin = false
    }

    /// Create a macOS VM or import an installed Linux disk.
    struct Create: ParsableCommand {
        /// Parser settings and help for the `create` command.
        static let configuration = CommandConfiguration(
            commandName: "create", abstract: "Create a macOS VM or import an installed Linux disk.")
        /// Optional dedicated APFS mount for this VM and its snapshots.
        @Option(help: "Dedicated APFS mount under /Volumes.", completion: .directory) var storage: String?
        /// VM name. Optional in interactive mode.
        @Argument(help: "VM name. Optional in interactive mode.") var name: String?
        /// Choose settings in the terminal.
        @Flag(help: "Choose settings in the terminal.") var interactive = false
        /// Named configuration profile.
        @Option(help: "Named configuration profile.", completion: .profiles) var profile: String?
        /// macos (default) or linux.
        @Option(help: "macos (default) or linux.", completion: .list(["macos","linux"])) var os: String?
        /// Bash script to run once as guest root on a fresh macOS installation.
        @Option(help: "Stage a first-boot Bash script as guest root (fresh macOS only).", completion: .file()) var userData: String?
        /// Installed ARM64 EFI raw disk.
        @Option(help: "Installed ARM64 EFI raw disk.", completion: .file()) var image: String?
        /// Source template.
        @Option(help: "Source template.", completion: .templates) var from: String?
        /// First administrator's display name.
        @Option(help: "First administrator's display name.") var fullName: String?
        /// Enable graphical automatic login.
        @Flag(help: "Enable graphical automatic login.") var autoLogin = false
        /// Guest resources, login and retention shared by create and environment run.
        @OptionGroup var creation: CreationOptions
    }

    /// Start a stopped machine.
    struct Run: ParsableCommand {
        /// Parser settings and help for the `run` command.
        static let configuration = CommandConfiguration(
            commandName: "run", abstract: "Start a stopped machine.")
        /// VM name.
        @Argument(help: "VM name.", completion: .machines) var name: String
        /// Disk attachments, shared directory and first-boot input.
        @OptionGroup var boot: BootOptions
    }

    /// Shut down and boot again.
    struct Restart: ParsableCommand {
        /// Parser settings and help for the `restart` command.
        static let configuration = CommandConfiguration(
            commandName: "restart", abstract: "Shut down and boot again.")
        /// VM name.
        @Argument(help: "VM name.", completion: .machines) var name: String
        /// Cut power. Unsaved work can be lost.
        @Flag(help: "Cut power. Unsaved work can be lost.") var force = false
    }

    /// Pause execution.
    struct Pause: ParsableCommand {
        /// Parser settings and help for the `pause` command.
        static let configuration = CommandConfiguration(
            commandName: "pause", abstract: "Pause execution.")
        /// VM name.
        @Argument(help: "VM name.", completion: .machines) var name: String
    }

    /// Resume a paused VM.
    struct Resume: ParsableCommand {
        /// Parser settings and help for the `resume` command.
        static let configuration = CommandConfiguration(
            commandName: "resume", abstract: "Resume a paused VM.")
        /// VM name.
        @Argument(help: "VM name.", completion: .machines) var name: String
    }

    /// Request shutdown without cutting power.
    struct Stop: ParsableCommand {
        /// Parser settings and help for the `stop` command.
        static let configuration = CommandConfiguration(
            commandName: "stop", abstract: "Request shutdown without cutting power.")
        /// VM name.
        @Argument(help: "VM name.", completion: .machines) var name: String
        /// Cut power. Unsaved work can be lost.
        @Flag(help: "Cut power. Unsaved work can be lost.") var force = false
    }

    /// Delete a stopped VM and its snapshots.
    struct Rm: ParsableCommand {
        /// Parser settings and help for the `rm` command.
        static let configuration = CommandConfiguration(
            commandName: "rm", abstract: "Delete a stopped VM and its snapshots.")
        /// VM name.
        @Argument(help: "VM name.", completion: .machines) var name: String
        /// Confirm deletion or replacement.
        @Flag(help: "Confirm deletion or replacement.") var yes = false
    }
}
