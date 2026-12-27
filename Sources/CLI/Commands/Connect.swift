import Foundation

struct ConnectionStatus: Encodable {
    let installed: Bool
    let active: Bool
    let recentEndpoint: String?

    init(root: URL) {
        installed = FileManager.default.fileExists(atPath: "/Library/LaunchDaemons/com.spooktacular.app.connect.plist")
        let lock = open(root.appendingPathComponent("lock").path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        defer { if lock >= 0 { close(lock) } }
        active = lock >= 0 && flock(lock, LOCK_SH | LOCK_NB) != 0 && errno == EWOULDBLOCK
        let file = root.appendingPathComponent("connected")
        if active, let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
           (-20...0).contains(modified.timeIntervalSinceNow),
           let endpoint = try? String(contentsOf: file, encoding: .utf8), (try? ServerConnection.parse(endpoint)) != nil {
            recentEndpoint = endpoint
        } else {
            recentEndpoint = nil
        }
    }
}

extension CLI {
    func connectionRoot(_ directory: String?) -> URL {
        let root = directory.map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".spook-server", isDirectory: true)
        return root.standardizedFileURL
    }

    mutating func connect(_ options: Spook.ConnectRun) throws {
        let connection = ServerConnection(endpoint: options.endpoint,
            runtime: ConnectRuntime(root: connectionRoot(options.directory)))
        _ = try ServerConnection.parse(options.endpoint)
        guard !asJSON else { throw Failure("Use spook connect status --json for connection state.", code: 2) }
        if dryRun { return try result("Would connect to \(options.endpoint) in the foreground.") }
        pending = { try await connection.run() }
    }

    func connectionStatus(_ options: Spook.ConnectStatus) throws {
        let state = ConnectionStatus(root: connectionRoot(options.directory))
        if asJSON { return try json(state) }
        let activity = state.recentEndpoint.map { "Recent inventory stream to \($0)" }
            ?? (state.active ? "Running without a recent stream" : "Inactive")
        output("Start at boot    \(state.installed ? "installed" : "not installed")\nConnection       \(activity)")
    }

    func configureConnection(_ endpoint: String?) throws {
        if let endpoint { _ = try ServerConnection.parse(endpoint) }
        let install = endpoint != nil
        if dryRun {
            return try result(install ? "Would install the connection at boot." : "Would remove the connection at boot.")
        }
        if let endpoint {
            let root = connectionRoot(nil)
            let connection = ServerConnection(endpoint: endpoint, runtime: ConnectRuntime(root: root))
            try connection.validateEnrollment()
            let profiles = try connection.profiles()
            try connection.checkService(send(Request(command: .info)), profiles: profiles)
        }
        let app = "/Applications/Spooktacular.app"
        let verify = Process()
        verify.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        verify.arguments = ["--verify", "--strict", "--deep", "-R=" + requirement("com.spooktacular.app"), app]
        try verify.run()
        verify.waitUntilExit()
        guard verify.terminationStatus == 0 else { throw Failure("Verify the signed Spooktacular installation.") }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        task.arguments = (noInput ? ["-n"] : []) + ["--", "/bin/bash", app + "/Contents/Resources/service-control"]
            + (endpoint.map { ["connect-install", $0] } ?? ["connect-uninstall"])
        task.standardOutput = FileHandle.standardError
        try task.run()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw Failure("Could not change connection startup. Check administrator access and spook connect status.") }
        try result(install ? "Installed. Check spook connect status." : "Removed startup registration. Enrollment files retained.")
    }
}
