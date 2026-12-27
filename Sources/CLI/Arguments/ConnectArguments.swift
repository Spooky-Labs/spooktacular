import ArgumentParser

extension Spook {
    struct Connect: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "connect", abstract: "Connect this Mac to Spooktacular Server.",
            discussion: "Use spook connect https://HOST:PORT to run in the foreground. Install enables startup at boot.",
            subcommands: [ConnectRun.self, ConnectInstall.self, ConnectStatus.self, ConnectUninstall.self])
    }

    struct ConnectRun: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "run", abstract: "Maintain a foreground connection until interrupted.",
            discussion: "The word run is optional. Without profiles.json this Mac reports inventory only.")
        @Argument(help: "Server HTTPS origin.") var endpoint: String
        @Option(help: "Private enrollment directory (default ~/.spook-server).", completion: .directory)
        var directory: String?
    }

    struct ConnectInstall: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "install", abstract: "Start at boot as the registered operator using ~/.spook-server. Requires sudo.")
        @Argument(help: "Server HTTPS origin.") var endpoint: String
    }

    struct ConnectStatus: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "status", abstract: "Show startup registration and recent connection activity.")
        @Option(help: "Private enrollment directory (default ~/.spook-server).", completion: .directory)
        var directory: String?
    }

    struct ConnectUninstall: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "uninstall", abstract: "Remove startup registration and keep enrollment files. Requires sudo.")
    }
}
