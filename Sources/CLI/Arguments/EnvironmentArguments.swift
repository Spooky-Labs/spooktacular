import ArgumentParser

extension Spook {
    /// Builds and applies local recipes, or publishes and verifies signed registry recipes.
    struct Environment: ParsableCommand {
        /// Parser configuration.
        static let configuration = CommandConfiguration(commandName: "environment", abstract: "Build, inspect and stage guest recipes.", subcommands: [EnvBuild.self, EnvInspect.self, EnvPush.self, EnvPull.self, EnvRun.self])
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

    /// Start a fresh Mac with a first-boot recipe. Requires host sudo. Returns before setup completes.
    struct EnvRun: ParsableCommand {
        /// Parser configuration.
        static let configuration = CommandConfiguration(commandName: "run", abstract: "Start a fresh Mac with a first-boot recipe. Requires host sudo. Returns before setup completes.")
        /// Local file or oci://registry/repository:tag.
        @Argument(help: "Local file or oci://registry/repository:tag.") var environment: String
        /// New VM name.
        @Option(help: "New VM name.") var name: String
        /// Expected GitHub Actions signing workflow URL for other publishers.
        @Option(help: "Expected GitHub Actions signing workflow URL for other publishers.") var identity: String?
        /// Guest resources, login and retention shared by create and environment run.
        @OptionGroup var creation: CreationOptions
        /// Disk attachments, shared directory and first-boot input.
        @OptionGroup var boot: BootOptions
    }
}
