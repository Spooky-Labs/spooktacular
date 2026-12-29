import Foundation
import Synchronization

private final class BlockingReply: Sendable {
    private let result = Mutex<Result<Data, Error>?>(nil)
    private let done = DispatchSemaphore(value: 0)

    func finish(_ value: Result<Data, Error>) {
        let accepted = result.withLock { current in
            guard current == nil else { return false }
            current = value
            return true
        }
        if accepted { done.signal() }
    }

    func receive(until deadline: DispatchTime) throws -> Data {
        guard done.wait(timeout: deadline) == .success else { throw serviceTimeout }
        guard let value = result.withLock({ $0 }) else { throw Failure("Missing service response.") }
        return try value.get()
    }
}

private let serviceTimeout = Failure("Timed out waiting for spookd. Check spook ps before retrying.")

private func serviceConnection() -> NSXPCConnection {
    let connection = NSXPCConnection(machServiceName: serviceName, options: .privileged)
    connection.setCodeSigningRequirement(requirement("com.spooktacular.app"))
    return connection
}

private typealias Completion = @Sendable (Result<Data, Error>) -> Void

private func activate(_ connection: NSXPCConnection, finish: @escaping Completion) {
    connection.remoteObjectInterface = NSXPCInterface(with: SpookService.self)
    let disconnected: @Sendable () -> Void = {
        finish(.failure(Failure("Cannot connect to spookd. Check service installation, signing and user access.")))
    }
    connection.invalidationHandler = disconnected
    connection.interruptionHandler = disconnected
    connection.resume()
}

private func submit(_ data: Data, image: FileHandle?, over connection: NSXPCConnection, finish: @escaping Completion) {
    guard let proxy = connection.remoteObjectProxyWithErrorHandler({ error in
        finish(.failure(Failure("Cannot contact spookd. \(error.localizedDescription)")))
    }) as? SpookService else {
        finish(.failure(Failure("Cannot access spookd.")))
        return
    }
    proxy.perform(data, image: image) { finish(.success($0)) }
}

private func decodeResponse(_ bytes: Data) throws -> Response {
    let response = try JSONDecoder().decode(Response.self, from: bytes)
    if let error = response.error { throw Failure(error) }
    return response
}

/// Sends a synchronous, single-use request to the signed service.
func sendRequest(_ request: Request, image: FileHandle?, timeout: DispatchTime? = nil,
                 writer: UserDataWriter? = nil) throws -> Response {
    let connection = serviceConnection()
    if let writer {
        connection.exportedInterface = NSXPCInterface(with: UserDataWriter.self)
        connection.exportedObject = writer
    }
    return try exchange(request, image: image, over: connection, timeout: timeout)
}

/// Performs a blocking exchange only for synchronous commands. Keep this off the daemon's main actor.
func exchange(_ request: Request, image: FileHandle?, over connection: NSXPCConnection,
              timeout: DispatchTime? = nil) throws -> Response {
    let data = try JSONEncoder().encode(request)
    let pending = BlockingReply()
    activate(connection, finish: pending.finish)
    defer { connection.invalidate() }
    submit(data, image: image, over: connection, finish: pending.finish)
    let slow: [Request.Command] = [.create, .createPlaced, .createUserData, .createOfflineKeys, .storageMove, .image,
                                   .templateCreate, .templateExport, .templateImport, .snapshotCreate, .snapshotRestore]
    let deadline = timeout ?? (slow.contains(request.command) ? .distantFuture : .now() + 60)
    return try decodeResponse(pending.receive(until: deadline))
}

/// Arbitrates one XPC reply, cancellation, deadline or disconnect, including before registration.
final class AsyncReply: Sendable {
    private enum State {
        case initial
        case waiting(CheckedContinuation<Data, Error>)
        case early(Result<Data, Error>)
        case finished
    }
    private let state = Mutex<State>(.initial)

    /// Accepts only the first outcome. Never resume under the lock.
    func finish(_ result: Result<Data, Error>) {
        let continuation = state.withLock { state -> CheckedContinuation<Data, Error>? in
            switch state {
            case .initial:
                state = .early(result)
            case .waiting(let continuation):
                state = .finished
                return continuation
            case .early, .finished: break
            }
            return nil
        }
        continuation?.resume(with: result)
    }

    /// Suspends one caller until completion. Cancellation only ends the local wait.
    func receive(until deadline: ContinuousClock.Instant, submit: () -> Void) async throws -> Data {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            guard deadline > .now else { throw serviceTimeout }
            let timer = Task {
                try await Task.sleep(until: deadline, clock: .continuous)
                finish(.failure(serviceTimeout))
            }
            defer { timer.cancel() }
            return try await withCheckedThrowingContinuation { continuation in
                let early = state.withLock { state -> Result<Data, Error>? in
                    switch state {
                    case .initial:
                        state = .waiting(continuation)
                        return nil
                    case .early(let result):
                        state = .finished
                        return result
                    case .waiting, .finished:
                        return .failure(Failure("An XPC reply can only be awaited once."))
                    }
                }
                if let early { continuation.resume(with: early) }
                else { submit() }
            }
        } onCancel: {
            self.finish(.failure(CancellationError()))
        }
    }
}

/// Suspends an asynchronous command while the signed daemon processes its request.
func sendAsyncRequest(_ request: Request, deadline: ContinuousClock.Instant) async throws -> Response {
    try await exchangeAsync(request, over: serviceConnection(), deadline: deadline)
}

/// Owns one activated connection. A local timeout cannot establish whether a daemon mutation ran.
func exchangeAsync(_ request: Request, image: FileHandle? = nil, over connection: NSXPCConnection,
                   deadline: ContinuousClock.Instant) async throws -> Response {
    let data = try JSONEncoder().encode(request)
    let reply = AsyncReply()
    activate(connection, finish: reply.finish)
    defer { connection.invalidate() }
    let bytes = try await reply.receive(until: deadline) {
        submit(data, image: image, over: connection, finish: reply.finish)
    }
    try Task.checkCancellation()
    return try decodeResponse(bytes)
}

extension Request {
    /// Older daemons must reject requests with an instance precondition.
    var wireRequest: Request {
        var wire = self
        if expectedInstance != nil { wire.protocolVersion = guardedRequestVersion }
        return wire
    }
}

extension Response {
    func checked() throws -> Response {
        guard protocolVersion == spookProtocolVersion else {
            throw Failure("Incompatible service protocol. Update the CLI and daemon together.")
        }
        return self
    }
}
