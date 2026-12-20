import ArgumentParser
import Foundation

/// The root command and subcommand tree for the spook executable.
struct Spook: AsyncParsableCommand {
    /// The root command's name, version, examples, and registered subcommands.
    static let configuration = CommandConfiguration(
        commandName: "spook",
        abstract: "macOS VMs on Apple Silicon",
        discussion: "Start with spook create dev, then spook run dev --wait. See man spook for examples.",
        version: "spook \(spookVersion) · Spooky Labs",
        subcommands: [
            Info.self, Environment.self, Storage.self, Volume.self, Disk.self, Doctor.self, Service.self, Image.self, Network.self,
            Template.self, Snapshot.self, Account.self, Config.self, System.self,
            Create.self, Install.self, Run.self, Restart.self, Wait.self, Provision.self,
            Ps.self, Top.self, Stats.self, Inspect.self, Ip.self,
            Ssh.self, Exec.self, Cp.self, Pause.self, Resume.self,
            Stop.self, Rm.self, Logs.self, Events.self,
        ])
    /// Flags shared by all command groups.
    @OptionGroup var options: CommonOptions
}

/// Output, interactivity, and preview settings shared across commands.
struct CommonOptions: ParsableArguments {
    /// The ANSI output policy for this invocation.
    @Option(help: "auto, always or never.") var color: ColorMode = .auto
    /// Machine-readable results.
    @Flag(help: "Machine-readable results.") var json = false
    /// Suppress progress and success messages.
    @Flag(name: .shortAndLong, help: "Suppress progress and success messages.") var quiet = false
    /// Show request diagnostics on stderr.
    @Flag(name: .shortAndLong, help: "Show request diagnostics on stderr.") var verbose = false
    /// Never ask for interactive input.
    @Flag(help: "Never ask for interactive input.") var noInput = false
    /// Preview a change without applying it.
    @Flag(help: "Preview a change without applying it.") var dryRun = false
}

extension ColorMode: ExpressibleByArgument {}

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
        /// Optionally check whether spookd can read an existing dedicated directory.
        @Option(help: "Check service read access to an existing Spooktacular folder on this APFS mount.")
        var storage: String?
        /// Check guest readiness from the service and batch login from the invoking process.
        @Option(help: "Check the guest SSH greeting and batch OpenSSH login independently.", completion: .machines)
        var guest: String?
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

    /// Manage the local daemon.
    struct Service: ParsableCommand {
        /// Parser settings and help for the `service` command.
        static let configuration = CommandConfiguration(
            commandName: "service", abstract: "Manage the local daemon.",
            subcommands: [StatusCommand.self])
    }

    /// Manage cached restore images.
    struct Image: ParsableCommand {
        /// Parser settings and help for the `image` command.
        static let configuration = CommandConfiguration(
            commandName: "image", abstract: "Manage cached restore images.",
            subcommands: [Pull.self, ImageList.self, ImageRemove.self])
    }

    /// Show NAT reservations.
    struct Network: ParsableCommand {
        /// Parser settings and help for the `network` command.
        static let configuration = CommandConfiguration(
            commandName: "network", abstract: "Show NAT reservations.",
            subcommands: [NetworkList.self])
    }

    /// Manage reusable stopped VM templates.
    struct Template: ParsableCommand {
        /// Parser settings and help for the `template` command.
        static let configuration = CommandConfiguration(
            commandName: "template", abstract: "Manage reusable stopped VM templates.",
            subcommands: [TemplateList.self, TemplateCreate.self, TemplateRemove.self])
    }

    /// Capture and restore offline snapshots.
    struct Snapshot: ParsableCommand {
        /// Parser settings and help for the `snapshot` command.
        static let configuration = CommandConfiguration(
            commandName: "snapshot", abstract: "Capture and restore offline snapshots.",
            subcommands: [SnapshotList.self, SnapshotCreate.self, SnapshotRestore.self, SnapshotRemove.self])
    }

    /// Manage guest users.
    struct Account: ParsableCommand {
        /// Parser settings and help for the `account` command.
        static let configuration = CommandConfiguration(
            commandName: "account", abstract: "Manage guest users.",
            subcommands: [Add.self])
    }

    /// Set defaults and named profiles.
    struct Config: ParsableCommand {
        /// Parser settings and help for the `config` command.
        static let configuration = CommandConfiguration(
            commandName: "config", abstract: "Set defaults and named profiles.",
            subcommands: [ConfigList.self, SetOption.self, Unset.self])
    }

    /// Inspect and clean up VM storage.
    struct System: ParsableCommand {
        /// Parser settings and help for the `system` command.
        static let configuration = CommandConfiguration(
            commandName: "system", abstract: "Inspect and clean up VM storage.",
            subcommands: [Df.self, Prune.self])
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
        /// Place public keys directly on the unbooted guest disk.
        @Flag(help: "Install --ssh-key files before boot on fresh macOS (requires host sudo).") var offlineKeys = false
        /// Bash script to run once as guest root on a fresh macOS installation.
        @Option(help: "Stage a first-boot Bash script as guest root (fresh macOS only).", completion: .file()) var userData: String?
        /// Local macOS restore image.
        @Option(help: "Local macOS restore image.", completion: .file(extensions: ["ipsw"])) var ipsw: String?
        /// Installed ARM64 EFI raw disk.
        @Option(help: "Installed ARM64 EFI raw disk.", completion: .file()) var image: String?
        /// Source template.
        @Option(help: "Source template.", completion: .templates) var from: String?
        /// Virtual CPU count.
        @Option(help: "Virtual CPU count.") var cpus: Int?
        /// Memory in GiB, e.g. 8G.
        @Option(help: "Memory in GiB, e.g. 8G.") var memory: String?
        /// Virtual disk size, e.g. 64G.
        @Option(help: "Virtual disk size, e.g. 64G.") var disk: String?
        /// Guest login name.
        @Option(help: "Guest login name.") var user: String?
        /// First administrator's display name.
        @Option(help: "First administrator's display name.") var fullName: String?
        /// Public key file. Repeat for multiple keys.
        @Option(name: .customLong("ssh-key"), help: "Public key file. Repeat for multiple keys.", completion: .file()) var keys: [String] = []
        /// Enable graphical automatic login.
        @Flag(help: "Enable graphical automatic login.") var autoLogin = false
        /// Disable guest SSH.
        @Flag(help: "Disable guest SSH.") var noRemoteLogin = false
        /// Delete the guest after shutdown.
        @Flag(help: "Delete the guest after shutdown.") var ephemeral = false
    }

    /// Start a stopped machine.
    struct Run: ParsableCommand {
        /// Parser settings and help for the `run` command.
        static let configuration = CommandConfiguration(
            commandName: "run", abstract: "Start a stopped machine.")
        /// VM name.
        @Argument(help: "VM name.", completion: .machines) var name: String
        /// Wait for an SSH greeting. Login requires separate credentials.
        @Flag(help: "Wait for an SSH greeting. Login requires separate credentials.") var wait = false
        /// Confirm a fresh login to a provisioned VM after startup.
        @Flag(help: "Wait for a verified batch SSH login to a provisioned guest.") var waitAuthenticated = false
        /// Persistent data volumes attached for this boot.
        @Option(help: "Attach a named data disk for this boot. Repeatable.") var volume: [String] = []
        /// Read-only installation directory.
        @Option(help: "Share a host directory read-only for this boot.", completion: .directory) var share: String?
        /// Run a local script in the guest.
        @Option(help: "Run a local script in the guest.", completion: .file()) var setup: String?
        /// Timeout in seconds, 1–86400.
        @Option(help: "Timeout in seconds, 1–86400.") var timeout: Int?
        /// Explicit SSH public keys to install during first boot.
        @Option(name: .customLong("ssh-key"), help: "Install a public key on first macOS boot. Repeatable.", completion: .file()) var keys: [String] = []
        /// Read passwords from a pipe.
        @Flag(help: "Read passwords from a pipe.") var passwordStdin = false
    }

    /// Shut down and boot again.
    struct Restart: ParsableCommand {
        /// Parser settings and help for the `restart` command.
        static let configuration = CommandConfiguration(
            commandName: "restart", abstract: "Shut down and boot again.")
        /// VM name.
        @Argument(help: "VM name.", completion: .machines) var name: String
        /// Wait for SSH.
        @Flag(help: "Wait for SSH.") var wait = false
        /// Confirm a fresh login to a provisioned VM after startup.
        @Flag(help: "Wait for a verified batch SSH login to a provisioned guest.") var waitAuthenticated = false
        /// Run a local script in the guest.
        @Option(help: "Run a local script in the guest.", completion: .file()) var setup: String?
        /// Timeout in seconds, 1–86400.
        @Option(help: "Timeout in seconds, 1–86400.") var timeout: Int?
        /// Request shutdown using SSH and guest sudo.
        @Flag(help: "Request shutdown using SSH and guest sudo.") var ssh = false
        /// Supply the guest administrator password for sudo over a trusted SSH session.
        @Flag(help: "With --ssh, read the guest sudo password from standard input.") var passwordStdin = false
        /// Cut power. Unsaved work can be lost.
        @Flag(help: "Cut power. Unsaved work can be lost.") var force = false
    }

    /// Wait for an SSH greeting or check HTTPS from the guest.
    struct Wait: ParsableCommand {
        /// Parser settings and help for the `wait` command.
        static let configuration = CommandConfiguration(
            commandName: "wait", abstract: "Wait for an SSH greeting, verified SSH login or guest HTTPS.")
        /// Verify the operator can run a command without prompting.
        @Flag(help: "Run true over a fresh, verified batch SSH connection.") var authenticated = false
        /// Optional HTTPS destination checked from the guest.
        @Option(help: "Use verified batch SSH to check HTTPS from the guest to a DNS hostname.")
        var https: String?
        /// VM name.
        @Argument(help: "VM name.", completion: .machines) var name: String
        /// Timeout in seconds, 1–86400.
        @Option(help: "Timeout in seconds, 1–86400.") var timeout: Int?
    }

    /// Install SSH public keys on a running Mac or retry first-boot key setup.
    struct Provision: ParsableCommand {
        /// Parser settings and help for the `provision` command.
        static let configuration = CommandConfiguration(
            commandName: "provision", abstract: "Install SSH public keys on a running Mac or retry first-boot key setup.",
            discussion: "Use only on a trusted network. Provisioning accepts the first host key for this VM and rejects changed keys.")
        /// VM name.
        @Argument(help: "VM name.", completion: .machines) var name: String
        /// Install this public key instead of retrying the saved keys. Repeat for multiple files.
        @Option(name: .customLong("ssh-key"), help: "Install this public key instead of retrying the saved keys. Repeat for multiple files.", completion: .file()) var keys: [String] = []
        /// Timeout in seconds, 1–86400.
        @Option(help: "Timeout in seconds, 1–86400.") var timeout: Int?
        /// Replace inherited SSH server keys on a new clone of a provisioned macOS guest.
        @Flag(help: "Rotate a prepared Mac clone's SSH host keys using the trusted source alias.") var rotateHostKeys = false
        /// Read the existing guest password from a pipe.
        @Flag(help: "Read the existing guest password from a pipe.") var passwordStdin = false
    }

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

    /// Monitor guests interactively. Arrow keys select, Return opens SSH, q quits.
    struct Top: AsyncParsableCommand {
        /// Parser settings and help for the `top` command.
        static let configuration = CommandConfiguration(
            commandName: "top", abstract: "Monitor guests interactively. Arrow keys select, Return opens SSH, q quits.")
        /// Show CPU and memory use for the selected guest through trusted SSH.
        @Flag(help: "Show CPU and memory use for the selected guest through trusted SSH.") var guest = false
        /// Refresh interval in seconds (0.25–3600).
        @Option(help: "Refresh interval in seconds (0.25–3600).") var interval: Double = 2
    }

    /// Show host load, VM allocations and uptime.
    struct Stats: AsyncParsableCommand {
        /// Parser settings and help for the `stats` command.
        static let configuration = CommandConfiguration(
            commandName: "stats", abstract: "Show host load, VM allocations and uptime.")
        /// Measure CPU, memory, network and disk over trusted SSH for up to two guests at a time.
        @Flag(help: "Measure CPU, memory, network and disk over trusted SSH for up to two guests at a time.") var guest = false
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

    /// Print the guest address.
    struct Ip: ParsableCommand {
        /// Parser settings and help for the `ip` command.
        static let configuration = CommandConfiguration(
            commandName: "ip", abstract: "Print the guest address.")
        /// VM name.
        @Argument(help: "VM name.", completion: .machines) var name: String
    }

    /// Open an interactive SSH session.
    struct Ssh: ParsableCommand {
        /// Parser settings and help for the `ssh` command.
        static let configuration = CommandConfiguration(
            commandName: "ssh", abstract: "Open an interactive SSH session.")
        /// VM name.
        @Argument(help: "VM name.", completion: .machines) var name: String
    }

    /// Run a command after -- on one or all running guests.
    struct Exec: AsyncParsableCommand {
        /// Parser settings and help for the `exec` command.
        static let configuration = CommandConfiguration(
            commandName: "exec", abstract: "Run a command after -- on one or all running guests.")
        /// The target machine, omitted when selecting all running guests.
        @Argument(completion: .machines) var name: String?
        /// Run sequentially on all running guests with key authentication.
        @Flag(help: "Run sequentially on all running guests with key authentication.") var all = false
        /// Stop the local SSH process after this many seconds.
        @Option(help: "Stop the local SSH process after this many seconds.") var timeout: Int?
        /// A single script to evaluate explicitly in the guest shell.
        @Option(help: "Run one script with /bin/sh -c instead of literal arguments after --.") var shell: String?
        /// Guest command and arguments after --.
        @Argument(parsing: .postTerminator, help: "Guest command and arguments after --.") var command: [String] = []
    }

    /// Copy a file or directory between this Mac and VM:path.
    struct Cp: AsyncParsableCommand {
        /// Parser settings and help for the `cp` command.
        static let configuration = CommandConfiguration(
            commandName: "cp", abstract: "Copy a file or directory between this Mac and VM:path.")
        /// The host path or VM-qualified path to read.
        @Argument(completion: .file()) var source: String
        /// The host path or VM-qualified path to write.
        @Argument(completion: .file()) var destination: String
        /// Timeout in seconds, 1–86400.
        @Option(help: "Timeout in seconds, 1–86400.") var timeout: Int?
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
        /// Request shutdown using SSH and guest sudo.
        @Flag(help: "Request shutdown using SSH and guest sudo.") var ssh = false
        /// Supply the guest administrator password for sudo over a trusted SSH session.
        @Flag(help: "With --ssh, read the guest sudo password from standard input.") var passwordStdin = false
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

    /// Check the local daemon.
    struct StatusCommand: ParsableCommand {
        /// Parser settings and help for the `status` command.
        static let configuration = CommandConfiguration(
            commandName: "status", abstract: "Check the local daemon.")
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

    /// Show guest subnets and MAC addresses.
    struct NetworkList: ParsableCommand {
        /// Parser settings and help for the `list` command.
        static let configuration = CommandConfiguration(
            commandName: "list", abstract: "Show guest subnets and MAC addresses.")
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

    /// Create a standard account with two passwords on stdin.
    struct Add: ParsableCommand {
        /// Parser settings and help for the `add` command.
        static let configuration = CommandConfiguration(
            commandName: "add", abstract: "Create a standard account with two passwords on stdin.")
        /// VM name.
        @Argument(help: "VM name.", completion: .machines) var name: String
        /// The new standard account's short name.
        @Option var user: String
        /// Read passwords from a pipe.
        @Flag(help: "Read passwords from a pipe.") var passwordStdin = false
    }

    /// Print saved settings and defaults.
    struct ConfigList: ParsableCommand {
        /// Parser settings and help for the `list` command.
        static let configuration = CommandConfiguration(
            commandName: "list", abstract: "Print saved settings and defaults.")
    }

    /// Sets a CPU, memory, disk or user default or profile value, the default timeout, or the library path.
    struct SetOption: ParsableCommand {
        /// Parser settings and help for the `set` command.
        static let configuration = CommandConfiguration(
            commandName: "set", abstract: "Set defaults.cpus, defaults.memory, defaults.disk, defaults.timeout, profiles.NAME.KEY or storage.path.")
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

extension Spook {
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

    /// Builds and applies local recipes, or publishes and verifies signed registry recipes.
    struct Environment: ParsableCommand {
        /// Parser configuration.
        static let configuration = CommandConfiguration(commandName: "environment", abstract: "Build, inspect and apply signed guest setup recipes.", subcommands: [EnvBuild.self, EnvInspect.self, EnvApply.self, EnvPush.self, EnvPull.self, EnvRun.self])
    }

    /// Resolve local inheritance into a portable environment.
    struct EnvBuild: ParsableCommand {
        /// Parser configuration.
        static let configuration = CommandConfiguration(commandName: "build", abstract: "Resolve local inheritance into a portable environment.")
        /// Recipe or self-contained environment file.
        @Argument(help: "Recipe or self-contained environment file.") var file: String
        /// Destination file.
        @Option(help: "Destination file.") var output: String
    }

    /// Show the resolved guest setup steps without running them.
    struct EnvInspect: ParsableCommand {
        /// Parser configuration.
        static let configuration = CommandConfiguration(commandName: "inspect", abstract: "Show the resolved guest setup steps without running them.")
        /// Recipe or self-contained environment file.
        @Argument(help: "Recipe or self-contained environment file.") var file: String
    }

    /// Install an environment on an existing running guest over SSH.
    struct EnvApply: ParsableCommand {
        /// Parser configuration.
        static let configuration = CommandConfiguration(commandName: "apply", abstract: "Install an environment on an existing running guest over SSH.")
        /// Running VM name.
        @Argument(help: "Running VM name.") var name: String
        /// Recipe or self-contained environment file.
        @Argument(help: "Recipe or self-contained environment file.") var file: String
    }

    /// Publish an environment with ORAS and sign it with Cosign.
    struct EnvPush: ParsableCommand {
        /// Parser configuration.
        static let configuration = CommandConfiguration(commandName: "push", abstract: "Publish an environment with ORAS and sign it with Cosign.")
        /// Recipe or self-contained environment file.
        @Argument(help: "Recipe or self-contained environment file.") var file: String
        /// OCI registry reference.
        @Argument(help: "OCI registry reference.") var reference: String
    }

    /// Verify and download a signed environment.
    struct EnvPull: ParsableCommand {
        /// Parser configuration.
        static let configuration = CommandConfiguration(commandName: "pull", abstract: "Verify and download a signed environment.")
        /// OCI registry reference.
        @Argument(help: "OCI registry reference.") var reference: String
        /// Destination file.
        @Option(help: "Destination file.") var output: String
        /// Expected GitHub Actions signing workflow URL for other publishers.
        @Option(help: "Expected GitHub Actions signing workflow URL for other publishers.") var identity: String?
    }

    /// Create a VM and install a local recipe or signed registry environment.
    struct EnvRun: ParsableCommand {
        /// Parser configuration.
        static let configuration = CommandConfiguration(commandName: "run", abstract: "Create a VM and install a local recipe or signed registry environment.")
        /// Local file or oci://registry/repository:tag.
        @Argument(help: "Local file or oci://registry/repository:tag.") var environment: String
        /// New VM name.
        @Option(help: "New VM name.") var name: String
        /// Independently verified SSH host public key for the Linux disk.
        @Option(help: "Linux guest SSH host public key file.") var hostKey: String?
        /// First-boot SSH public key for macOS.
        @Option(help: "First-boot SSH public key for macOS.") var sshKey: String?
        /// Supply macOS password on stdin.
        @Flag(help: "Supply macOS password on stdin.") var passwordStdin: Bool = false
        /// Installed ARM64 EFI Linux disk.
        @Option(help: "Installed ARM64 EFI Linux disk.") var image: String?
        /// Local macOS restore image.
        @Option(help: "Local macOS restore image.") var ipsw: String?
        /// Guest user.
        @Option(help: "Guest user.") var user: String?
        /// Number of CPUs.
        @Option(help: "Number of CPUs.") var cpus: Int?
        /// Guest memory.
        @Option(help: "Guest memory.") var memory: String?
        /// macOS boot disk capacity.
        @Option(help: "macOS boot disk capacity.") var disk: String?
        /// Delete the VM on stop.
        @Flag(help: "Delete the VM on stop.") var ephemeral: Bool = false
        /// Attach a named data disk for this boot.
        @Option(help: "Attach a named data disk for this boot.") var volume: [String] = []
        /// Read-only installation directory.
        @Option(help: "Read-only installation directory.") var share: String?
        /// Expected GitHub Actions signing workflow URL for other publishers.
        @Option(help: "Expected GitHub Actions signing workflow URL for other publishers.") var identity: String?
    }

}
