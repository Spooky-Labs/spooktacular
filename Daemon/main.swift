import Foundation

final class Service: NSObject, NSXPCListenerDelegate, SpookService {
    let manager: Manager
    let owner: uid_t

    init(manager: Manager, owner: uid_t) {
        self.manager = manager
        self.owner = owner
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        guard connection.effectiveUserIdentifier == owner else { return false }
        connection.setCodeSigningRequirement(requirement("com.spooktacular.app.cli"))
        connection.exportedInterface = NSXPCInterface(with: SpookService.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    func perform(_ request: Data, image: FileHandle?, reply: @escaping (Data) -> Void) {
        Task { @MainActor in
            let response: Response
            do {
                let command = try JSONDecoder().decode(Request.self, from: request)
                response = try await manager.handle(command, image: image)
            } catch {
                response = Response(error: error.localizedDescription)
            }
            reply((try? JSONEncoder().encode(response)) ?? Data())
        }
    }
}

guard geteuid() != 0, CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--owner",
      let owner = uid_t(CommandLine.arguments[2]), owner != 0 else {
    FileHandle.standardError.write(Data("Start spookd through its unprivileged launchd service.\n".utf8))
    exit(1)
}
umask(0o077)
let storageRoot = URL(fileURLWithPath: "/Library/Application Support/Spooktacular", isDirectory: true)
let service = try MainActor.assumeIsolated { try Service(manager: Manager(root: storageRoot), owner: owner) }
let listener = NSXPCListener(machServiceName: serviceName)
listener.delegate = service
listener.resume()
RunLoop.main.run()
