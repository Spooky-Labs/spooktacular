import Foundation

private final class Pending: @unchecked Sendable {
    private let lock = NSLock()
    private let done = DispatchSemaphore(value: 0)
    private var result: Result<Data, Error>?

    func finish(_ value: Result<Data, Error>) {
        lock.lock()
        defer { lock.unlock() }
        guard result == nil else { return }
        result = value
        done.signal()
    }

    func receive(until deadline: DispatchTime) throws -> Data {
        guard done.wait(timeout: deadline) == .success else {
            throw Failure("Timed out waiting for spookd. Check spook ps before retrying.")
        }
        lock.lock()
        defer { lock.unlock() }
        guard let result else { throw Failure("Missing service response.") }
        return try result.get()
    }
}

/// Sends a request to the privileged Mach service after setting the daemon signing requirement.
///
/// - Parameters:
///   - request: The operation to encode.
///   - image: An optional open image handle to pass over XPC.
///   - timeout: An absolute deadline, or nil for the command's default.
/// - Returns: A decoded reply without a service error.
/// - Throws: An error if the connection, operation, or decoding fails.
func sendRequest(_ request: Request, image: FileHandle?, timeout: DispatchTime? = nil) throws -> Response {
    let connection = NSXPCConnection(machServiceName: serviceName, options: .privileged)
    connection.setCodeSigningRequirement(requirement("com.spooktacular.app"))
    return try exchange(request, image: image, over: connection, timeout: timeout)
}

/// Performs a blocking exchange over a single-use XPC connection.
///
/// The connection is invalidated on return. Do not call this on the service's main actor. A client timeout does not cancel an operation already in progress.
///
/// - Parameters:
///   - request: The operation to deliver.
///   - image: A file handle for disk import, if needed.
///   - connection: A configured connection that this call resumes and owns.
///   - timeout: An absolute deadline. Installation and capture operations can wait indefinitely by default.
/// - Returns: The decoded service response.
/// - Throws: A transport, timeout, decoding, or service error.
func exchange(_ request: Request, image: FileHandle?, over connection: NSXPCConnection,
              timeout: DispatchTime? = nil) throws -> Response {
    let data = try JSONEncoder().encode(request)
    connection.remoteObjectInterface = NSXPCInterface(with: SpookService.self)
    let pending = Pending()
    let disconnected = {
        pending.finish(.failure(Failure("Cannot connect to spookd. Check service installation, signing and user access.")))
    }
    connection.invalidationHandler = disconnected
    connection.interruptionHandler = disconnected
    connection.resume()
    defer { connection.invalidate() }
    guard let proxy = connection.remoteObjectProxyWithErrorHandler({ error in
        pending.finish(.failure(Failure("Cannot contact spookd. \(error.localizedDescription)")))
    }) as? SpookService else { throw Failure("Cannot access spookd.") }
    proxy.perform(data, image: image) { pending.finish(.success($0)) }
    let slow: [Request.Command] = [.create, .image, .templateCreate, .snapshotCreate, .snapshotRestore]
    let deadline = timeout ?? (slow.contains(request.command) ? .distantFuture : .now() + 60)
    let bytes = try pending.receive(until: deadline)
    let response = try JSONDecoder().decode(Response.self, from: bytes)
    if let error = response.error { throw Failure(error) }
    return response
}
