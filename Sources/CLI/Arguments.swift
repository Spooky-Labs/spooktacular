import ArgumentParser
import Foundation

/// The root command and subcommand tree for the spook executable.
struct Spook: AsyncParsableCommand {
    /// The root command's name, version, examples, and registered subcommands.
    static let configuration = CommandConfiguration(
        commandName: "spook",
        abstract: "macOS VMs on Apple Silicon",
        discussion: "Start with spook create dev, then spook run dev. See man spook for examples.",
        version: "spook \(spookVersion) · Spooky Labs",
        subcommands: [
            Info.self, Storage.self, Volume.self, Disk.self, Doctor.self, Service.self, Connect.self, Image.self, Network.self,
            Template.self, Snapshot.self, Config.self, System.self,
            Create.self, Install.self, Run.self, Restart.self,
            Ps.self, Top.self, Stats.self, Inspect.self, Ip.self,
            Pause.self, Suspend.self, Resume.self,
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
