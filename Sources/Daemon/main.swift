import Foundation

guard geteuid() != 0, CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--owner",
      let owner = uid_t(CommandLine.arguments[2]), owner != 0 else {
    FileHandle.standardError.write(Data("Start spookd through its unprivileged launchd service.\n".utf8))
    exit(1)
}
umask(0o077)
let storageRoot = URL(fileURLWithPath: "/Library/Application Support/Spooktacular", isDirectory: true)
let service = try MainActor.assumeIsolated {
    let manager = try Manager(root: storageRoot, operatorID: owner, maintenance: {
        FileManager.default.fileExists(atPath: "/private/var/run/com.spooktacular.app.maintenance")
    })
    return Service(manager: manager, owner: owner)
}
let listener = NSXPCListener(machServiceName: serviceName)
listener.delegate = service
listener.resume()
RunLoop.main.run()
