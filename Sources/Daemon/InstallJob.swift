import Foundation

/// Coordinates operator cancellation and free-space checks for one unpublished VM.
@MainActor
final class InstallJob {
    private let paths: [URL]
    private let available: @Sendable (URL) throws -> UInt64
    private let interval: Duration
    private var task: Task<Response, Error>?
    private var failure: Failure?

    /// Watch the VM destination and, when downloading, the image cache and temporary directory.
    init(paths: [URL], interval: Duration = .seconds(1),
         available: @escaping @Sendable (URL) throws -> UInt64) {
        self.paths = paths
        self.interval = interval
        self.available = available
    }

    /// Accept a cancellation only while the install can still be prevented from publishing.
    @discardableResult
    func cancel(_ reason: Failure = Failure("Installation cancelled by operator.")) -> Bool {
        guard let task, failure == nil else { return false }
        failure = reason
        task.cancel()
        return true
    }

    private func check() async throws {
        try await StorageIO.read { [paths, available] in
            for path in paths {
                guard try available(path) > gib else {
                    throw Failure("Installation stopped. 1 GiB or less free at \(path.path). Free space before retrying.")
                }
            }
        }
    }

    private func monitor() async {
        do {
            while !Task.isCancelled {
                try await Task.sleep(for: interval)
                try await check()
            }
        } catch {
            if !Task.isCancelled { cancel(Failure(error.localizedDescription)) }
        }
    }

    /// Keep all reservations until the installer and staging cleanup have returned.
    func run(_ work: @escaping @MainActor () async throws -> Response) async throws -> Response {
        let operation = Task { @MainActor in
            defer { self.task = nil }
            try await self.check()
            try Task.checkCancellation()
            return try await work()
        }
        task = operation
        async let _: Void = monitor()
        do {
            return try await withTaskCancellationHandler {
                try await operation.value
            } onCancel: {
                operation.cancel()
            }
        } catch {
            throw failure ?? error
        }
    }
}
