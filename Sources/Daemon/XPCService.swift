import Foundation

/// The daemon's XPC listener delegate and implementation of ``SpookService``.
final class Service: NSObject, NSXPCListenerDelegate, SpookService, Sendable {
    /// The main-actor owner of this service's machines.
    let manager: Manager
    /// The host user ID designated to operate the daemon.
    let owner: uid_t

    /// Binds a machine manager to the operator selected at installation.
    init(manager: Manager, owner: uid_t) {
        self.manager = manager
        self.owner = owner
    }

    /// Admits the configured operator and requires the signed CLI identity on the connection.
    ///
    /// - Returns: False if the connecting process has a different effective user ID.
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        guard connection.effectiveUserIdentifier == owner else { return false }
        connection.setCodeSigningRequirement(requirement("com.spooktacular.app.cli"))
        connection.remoteObjectInterface = NSXPCInterface(with: UserDataWriter.self)
        connection.exportedInterface = NSXPCInterface(with: SpookService.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    /// Decodes a client request and dispatches it on the main actor.
    ///
    /// The reply carries a service error if decoding or execution fails. No raw request data is written to the journal.
    func perform(_ request: Data, image: FileHandle?, reply: @escaping @Sendable (Data) -> Void) {
        let caller: GuestPreparation.Caller?
        if let connection = NSXPCConnection.current() { caller = GuestPreparation.Caller(connection) }
        else { caller = nil }
        Task { @MainActor in
            let response: Response
            do {
                let command = try JSONDecoder().decode(Request.self, from: request)
                response = try await GuestPreparation.$caller.withValue(caller) {
                    try await manager.handle(command, image: image)
                }
            } catch {
                response = Response(error: error.localizedDescription)
            }
            reply((try? JSONEncoder().encode(response)) ?? Data())
        }
    }
}
