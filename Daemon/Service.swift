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
