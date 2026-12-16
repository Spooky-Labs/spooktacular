import ArgumentParser
import Foundation

// Argument Parser owns the command grammar, contextual help and shell completion.
struct Spook: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "spook",
        abstract: "macOS VMs on Apple Silicon",
        discussion: "Start with spook create dev, then spook run dev --wait. See man spook for examples.",
        version: "spook \(spookVersion) · Spooky Labs",
        subcommands: [
            Info.self, Doctor.self, Service.self, Image.self, Network.self,
            Template.self, Snapshot.self, Account.self, Config.self, System.self,
            Create.self, Run.self, Restart.self, Wait.self, Provision.self,
            Ps.self, Top.self, Stats.self, Inspect.self, Ip.self,
            Ssh.self, Exec.self, Cp.self, Pause.self, Resume.self,
            Stop.self, Rm.self, Logs.self, Events.self,
        ])
    @OptionGroup var options: CommonOptions
}

struct CommonOptions: ParsableArguments {
    @Option(help: "auto, always or never.") var color: ColorMode = .auto
    @Flag(help: "Machine-readable results.") var json = false
    @Flag(name: .shortAndLong, help: "Suppress progress and success messages.") var quiet = false
    @Flag(name: .shortAndLong, help: "Show request diagnostics on stderr.") var verbose = false
    @Flag(help: "Never ask for interactive input.") var noInput = false
    @Flag(help: "Preview a change without applying it.") var dryRun = false
}

extension ColorMode: ExpressibleByArgument {}

extension Spook {
    struct Info: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "info", abstract: "Show host capabilities and the service status.")
    }

    struct Doctor: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "doctor", abstract: "Diagnose the host, service, entitlements and storage.")
    }

    struct Service: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "service", abstract: "Manage the local daemon.",
            subcommands: [StatusCommand.self])
    }

    struct Image: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "image", abstract: "Manage cached restore images.",
            subcommands: [Pull.self, ImageList.self, ImageRemove.self])
    }

    struct Network: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "network", abstract: "Show NAT reservations.",
            subcommands: [NetworkList.self])
    }

    struct Template: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "template", abstract: "Manage reusable stopped VM templates.",
            subcommands: [TemplateList.self, TemplateCreate.self, TemplateRemove.self])
    }

    struct Snapshot: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "snapshot", abstract: "Capture and restore offline snapshots.",
            subcommands: [SnapshotList.self, SnapshotCreate.self, SnapshotRestore.self, SnapshotRemove.self])
    }

    struct Account: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "account", abstract: "Manage guest users.",
            subcommands: [Add.self])
    }

    struct Config: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "config", abstract: "Set defaults and named profiles.",
            subcommands: [ConfigList.self, SetOption.self, Unset.self])
    }

    struct System: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "system", abstract: "Inspect and clean up VM storage.",
            subcommands: [Df.self, Prune.self])
    }

    struct Create: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "create", abstract: "Create a macOS VM or import an installed Linux disk.")
        @Argument(help: "VM name. Optional in interactive mode.") var name: String?
        @Flag(help: "Choose settings in the terminal.") var interactive = false
        @Option(help: "Named configuration profile.", completion: .profiles) var profile: String?
        @Option(help: "macos (default) or linux.", completion: .list(["macos","linux"])) var os: String?
        @Option(help: "Local macOS restore image.", completion: .file(extensions: ["ipsw"])) var ipsw: String?
        @Option(help: "Installed ARM64 EFI raw disk.", completion: .file()) var image: String?
        @Option(help: "Source template.", completion: .templates) var from: String?
        @Option(help: "Virtual CPU count.") var cpus: Int?
        @Option(help: "Memory in GiB, e.g. 8G.") var memory: String?
        @Option(help: "Virtual disk size, e.g. 64G.") var disk: String?
        @Option(help: "Guest login name.") var user: String?
        @Option(help: "First administrator's display name.") var fullName: String?
        @Option(name: .customLong("ssh-key"), help: "Public key file. Repeat for multiple keys.", completion: .file()) var keys: [String] = []
        @Flag(help: "Enable graphical automatic login.") var autoLogin = false
        @Flag(help: "Disable guest SSH.") var noRemoteLogin = false
        @Flag(help: "Delete the guest after shutdown.") var ephemeral = false
    }

    struct Run: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "run", abstract: "Start a stopped machine.")
        @Argument(help: "VM name.", completion: .machines) var name: String
        @Flag(help: "Wait for SSH.") var wait = false
        @Option(help: "Run a local script in the guest.", completion: .file()) var setup: String?
        @Option(help: "Timeout in seconds, 1–86400.") var timeout: Int?
        @Flag(help: "Read passwords from a pipe.") var passwordStdin = false
    }

    struct Restart: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "restart", abstract: "Shut down and boot again.")
        @Argument(help: "VM name.", completion: .machines) var name: String
        @Flag(help: "Wait for SSH.") var wait = false
        @Option(help: "Run a local script in the guest.", completion: .file()) var setup: String?
        @Option(help: "Timeout in seconds, 1–86400.") var timeout: Int?
        @Flag(help: "Request shutdown using SSH and guest sudo.") var ssh = false
        @Flag(help: "Cut power. Unsaved work can be lost.") var force = false
    }

    struct Wait: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "wait", abstract: "Wait for the guest SSH server to send its greeting.")
        @Argument(help: "VM name.", completion: .machines) var name: String
        @Option(help: "Timeout in seconds, 1–86400.") var timeout: Int?
    }

    struct Provision: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "provision", abstract: "Retry SSH key installation.")
        @Argument(help: "VM name.", completion: .machines) var name: String
        @Option(help: "Timeout in seconds, 1–86400.") var timeout: Int?
        @Flag(help: "Read passwords from a pipe.") var passwordStdin = false
    }

    struct Ps: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "ps", abstract: "List active VMs.")
        @Flag(name: .shortAndLong, help: "Include stopped guests.") var all = false
        @Flag(help: "Refresh continuously. JSON writes one array per line.") var watch = false
        @Option(help: "Refresh interval in seconds (0.25–3600).") var interval: Double = 2
    }

    struct Top: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "top", abstract: "Monitor guests interactively. Arrow keys select, Return opens SSH, q quits.")
        @Flag(help: "Show CPU and memory use for the selected guest through trusted SSH.") var guest = false
        @Option(help: "Refresh interval in seconds (0.25–3600).") var interval: Double = 2
    }

    struct Stats: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "stats", abstract: "Show host load, VM allocations and uptime.")
        @Flag(help: "Measure CPU, memory, network and disk inside guests over trusted SSH.") var guest = false
        @Flag(help: "Refresh continuously.") var watch = false
        @Option(help: "Refresh interval in seconds (0.25–3600).") var interval: Double = 2
    }

    struct Inspect: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "inspect", abstract: "Show guest configuration and state as JSON.")
        @Argument(help: "VM name.", completion: .machines) var name: String
    }

    struct Ip: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "ip", abstract: "Print the guest address.")
        @Argument(help: "VM name.", completion: .machines) var name: String
    }

    struct Ssh: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "ssh", abstract: "Open an interactive SSH session.")
        @Argument(help: "VM name.", completion: .machines) var name: String
    }

    struct Exec: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "exec", abstract: "Run a command after -- on one or all running guests.")
        @Argument(completion: .machines) var name: String?
        @Flag(help: "Run sequentially on all running guests with key authentication.") var all = false
        @Option(help: "Stop the local SSH process after this many seconds.") var timeout: Int?
        @Argument(parsing: .postTerminator, help: "Guest command and arguments after --.") var command: [String] = []
    }

    struct Cp: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "cp", abstract: "Copy a file or directory between this Mac and VM:path.")
        @Argument(completion: .file()) var source: String
        @Argument(completion: .file()) var destination: String
        @Option(help: "Timeout in seconds, 1–86400.") var timeout: Int?
    }

    struct Pause: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "pause", abstract: "Pause execution.")
        @Argument(help: "VM name.", completion: .machines) var name: String
    }

    struct Resume: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "resume", abstract: "Resume a paused VM.")
        @Argument(help: "VM name.", completion: .machines) var name: String
    }

    struct Stop: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "stop", abstract: "Request shutdown without cutting power.")
        @Argument(help: "VM name.", completion: .machines) var name: String
        @Flag(help: "Request shutdown using SSH and guest sudo.") var ssh = false
        @Flag(help: "Cut power. Unsaved work can be lost.") var force = false
    }

    struct Rm: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "rm", abstract: "Delete a stopped VM and its snapshots.")
        @Argument(help: "VM name.", completion: .machines) var name: String
        @Flag(help: "Confirm deletion or replacement.") var yes = false
    }

    struct Logs: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "logs", abstract: "Read the daemon’s lifecycle log for a VM.")
        @Argument(help: "VM name.", completion: .machines) var name: String
        @Option(help: "Restrict history, for example 30m, 1h or 2d.") var since: String?
        @Flag(name: .shortAndLong, help: "Follow new events.") var follow = false
    }

    struct Events: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "events", abstract: "Stream daemon lifecycle events.")
        @Option(help: "Restrict history, for example 30m, 1h or 2d.") var since: String?
        @Flag(name: .shortAndLong, help: "Follow new events.") var follow = false
        @Flag(help: "Print the recent history and exit.") var once = false
    }

    struct StatusCommand: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "status", abstract: "Check the local daemon.")
    }

    struct Pull: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "pull", abstract: "Download and verify the latest compatible macOS image.")
    }

    struct ImageList: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "list", abstract: "List cached IPSWs.")
    }

    struct ImageRemove: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "rm", abstract: "Remove an unused cached IPSW.")
        @Argument(completion: .images) var image: String
        @Flag(help: "Confirm deletion or replacement.") var yes = false
    }

    struct NetworkList: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "list", abstract: "Show guest subnets and MAC addresses.")
    }

    struct TemplateList: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "list", abstract: "List reusable templates.")
    }

    struct TemplateCreate: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "create", abstract: "Capture a stopped VM.")
        @Argument var template: String
        @Option(completion: .machines) var from: String
    }

    struct TemplateRemove: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "rm", abstract: "Remove a template.")
        @Argument(completion: .templates) var template: String
        @Flag(help: "Confirm deletion or replacement.") var yes = false
    }

    struct SnapshotList: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "list", abstract: "List snapshots for one VM.")
        @Argument(help: "VM name.", completion: .machines) var name: String
    }

    struct SnapshotCreate: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "create", abstract: "Capture a stopped guest.")
        @Argument(help: "VM name.", completion: .machines) var name: String
        @Argument var label: String
    }

    struct SnapshotRestore: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "restore", abstract: "Replace the current disk and configuration.")
        @Argument(help: "VM name.", completion: .machines) var name: String
        @Argument(completion: .snapshots) var label: String
        @Flag(help: "Confirm deletion or replacement.") var yes = false
    }

    struct SnapshotRemove: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "rm", abstract: "Permanently remove a snapshot.")
        @Argument(help: "VM name.", completion: .machines) var name: String
        @Argument(completion: .snapshots) var label: String
        @Flag(help: "Confirm deletion or replacement.") var yes = false
    }

    struct Add: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "add", abstract: "Create a standard account with two passwords on stdin.")
        @Argument(help: "VM name.", completion: .machines) var name: String
        @Option var user: String
        @Flag(help: "Read passwords from a pipe.") var passwordStdin = false
    }

    struct ConfigList: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "list", abstract: "Print saved settings and defaults.")
    }

    struct SetOption: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "set", abstract: "Set defaults.cpus, defaults.memory, defaults.disk, defaults.timeout, profiles.NAME.KEY or storage.path.")
        @Argument var key: String
        @Argument var value: String
    }

    struct Unset: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "unset", abstract: "Remove a saved option.")
        @Argument var key: String
    }

    struct Df: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "df", abstract: "Show logical file sizes and allocated blocks by category.")
    }

    struct Prune: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "prune", abstract: "Preview unused restore images. Supply --yes to remove them.")
        @Flag(help: "Confirm deletion or replacement.") var yes = false
    }
}
