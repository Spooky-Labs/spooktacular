import Darwin
import Foundation
import Synchronization

/// Registry credentials and authentication challenges stay with the operator's ORAS installation.
struct ORASTransport: OCITransport {
    private let executable: URL
    private let plaintextForLoopback: Bool
    private let timeout: TimeInterval

    init() throws {
        try self.init(plaintextForLoopback: false)
    }

    /// Only a local registry integration test opts into plaintext. No flag or environment setting enables it.
    init(plaintextForLoopback: Bool, path: String? = ProcessInfo.processInfo.environment["SPOOK_ORAS_PATH"],
         timeout: TimeInterval = 600) throws {
        let candidates = path.map { [$0] } ?? ["/opt/homebrew/bin/oras", "/usr/local/bin/oras"]
        guard let binary = candidates.first(where: { candidate in
            var info = stat()
            return candidate.hasPrefix("/") && !candidate.utf8.contains(0)
                && stat(candidate, &info) == 0 && info.st_mode & S_IFMT == S_IFREG
                && access(candidate, X_OK) == 0
        }) else {
            throw Failure("Install ORAS with brew install oras or set SPOOK_ORAS_PATH to its absolute executable path.")
        }
        self.executable = URL(fileURLWithPath: binary)
        self.plaintextForLoopback = plaintextForLoopback
        self.timeout = timeout
    }

    func fetchManifest(_ reference: String) async throws -> Data {
        // Raw output preserves the exact bytes covered by the manifest digest.
        try await run(["manifest", "fetch", "--output", "-"], reference, limit: OCIImage.maxManifestSize)
    }

    func pushManifest(_ data: Data, to reference: String) async throws {
        try await run(["manifest", "push", "--media-type", OCIImage.manifestType],
                reference, upload: data, limit: OCIImage.maxManifestSize)
    }

    func fetchBlob(_ digest: String, size: Int, repository: String) async throws -> Data {
        guard (0...OCIImage.chunkSize).contains(size) else { throw Failure("Invalid OCI blob size.") }
        let data = try await run(["blob", "fetch", "--output", "-"], "\(repository)@\(digest)", limit: size)
        guard data.count == size else { throw Failure("The registry returned a truncated blob.") }
        return data
    }

    func pushBlob(_ data: Data, digest: String, repository: String) async throws {
        // A known size and digest let ORAS skip content already stored by the repository.
        try await run(["blob", "push", "--size", String(data.count)], "\(repository)@\(digest)",
                upload: data, limit: OCIImage.chunkSize)
    }

    @discardableResult
    private func run(_ command: [String], _ reference: String, upload: Data? = nil, limit: Int) async throws -> Data {
        // Never replay a mutable tag write. A timeout can mean it was already accepted.
        let attempts = command.starts(with: ["manifest", "push"]) ? 1 : 3
        for attempt in 1...attempts {
            try Task.checkCancellation()
            let cancelled = Cancellation()
            do {
                // Process I/O and wait are blocking. Keep them off Swift's cooperative pool.
                let data: Data = try await withTaskCancellationHandler {
                    try await withCheckedThrowingContinuation { continuation in
                        DispatchQueue.global(qos: .utility).async {
                            continuation.resume(with: Result {
                                try execute(command, reference, upload: upload, limit: limit,
                                            cancelled: { cancelled.flag.withLock { $0 } })
                            })
                        }
                    }
                } onCancel: { cancelled.flag.withLock { $0 = true } }
                try Task.checkCancellation()
                return data
            } catch let retry as Transient {
                guard attempt < attempts else { throw retry.failure }
                try await Task.sleep(for: .milliseconds((250 << (attempt - 1)) + Int.random(in: 0...125)))
            }
        }
        throw Failure("Registry transfer failed.")
    }

    private final class Cancellation: Sendable { let flag = Mutex(false) }

    private struct Transient: Error {
        let failure: Failure
    }

    private func execute(_ command: [String], _ reference: String, upload: Data?, limit: Int,
                         cancelled: () -> Bool) throws -> Data {
        if cancelled() { throw CancellationError() }
        if plaintextForLoopback {
            let registry = reference.prefix { $0 != "/" }
            guard registry.wholeMatch(of: /(?:127\.0\.0\.1|localhost|\[::1\])(?::[0-9]+)?/) != nil else {
                throw Failure("Plain HTTP is restricted to local registry tests.")
            }
        }
        // ORAS normally selects HTTP automatically for localhost. Require TLS explicitly.
        let process = Process()
        process.executableURL = executable
        process.arguments = command + ["--plain-http=\(plaintextForLoopback)", "--", reference] + (upload == nil ? [] : ["-"])
        var environment = ProcessInfo.processInfo.environment
        environment.removeValue(forKey: "ORAS_CACHE")
        process.environment = environment
        let errors = Pipe()
        process.standardError = errors
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        let pipe = upload == nil ? Pipe() : nil
        if let pipe { process.standardOutput = pipe }
        let input: FileHandle?
        if let upload {
            guard upload.count <= limit else { throw Failure("OCI upload exceeds the allowed size.") }
            input = try Self.privateInput(upload)
            process.standardInput = input
        } else {
            input = nil
        }
        defer { try? input?.close() }

        if cancelled() { throw CancellationError() }
        do { try process.run() }
        catch { throw Failure("Cannot start ORAS. Check its installation and permissions.") }
        defer {
            try? pipe?.fileHandleForReading.close()
            try? errors.fileHandleForReading.close()
            if process.isRunning { _ = kill(process.processIdentifier, SIGKILL) }
            process.waitUntilExit()
        }
        let deadline = DispatchTime.now() + timeout
        let (data, diagnostic) = try Self.receive(pipe, errors: errors, limit: limit, until: deadline, cancelled: cancelled)
        while process.isRunning {
            if cancelled() { throw CancellationError() }
            guard DispatchTime.now() < deadline else { throw Transient(failure: Failure("ORAS timed out.")) }
            Thread.sleep(forTimeInterval: 0.01)
        }
        guard process.terminationReason == .exit, process.terminationStatus == 0 else {
            let failure = Failure("ORAS \(command[0]) \(command[1]) failed. Check the registry, reference and oras login.")
            // Never surface registry text, credential helper output, or signed URLs.
            if diagnostic.contains(/(?i)\b(408|429|500|502|503|504)\b|connection reset|timed out|temporary failure|unexpected eof|i\/o timeout/) {
                throw Transient(failure: failure)
            }
            throw failure
        }
        return data
    }

    /// An unlinked file keeps credentials out of arguments and avoids SIGPIPE when ORAS skips an upload.
    private static func privateInput(_ data: Data) throws -> FileHandle {
        let file = try registryTransferFile()
        do {
            try VMArchive.requireSpace(on: file, for: UInt64(data.count))
            try file.write(contentsOf: data)
            try file.seek(toOffset: 0)
            return file
        } catch {
            try? file.close()
            throw Failure("Cannot stage the ORAS upload. Check temporary disk space.")
        }
    }

    /// Drain stderr alongside stdout to avoid pipe deadlock. Retain only a bounded
    /// diagnostic prefix for retry classification and poll for cancellation even on stalls.
    private static func receive(_ output: Pipe?, errors: Pipe, limit: Int, until deadline: DispatchTime,
                                cancelled: () -> Bool) throws -> (Data, String) {
        var sources = [errors, output].compactMap { pipe in
            pipe.map { pollfd(fd: $0.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0) }
        }
        var result = Data()
        var diagnostic = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while sources.contains(where: { $0.fd >= 0 }) {
            if cancelled() { throw CancellationError() }
            let now = DispatchTime.now()
            guard now < deadline else { throw Transient(failure: Failure("ORAS timed out.")) }
            let ms = (deadline.uptimeNanoseconds - now.uptimeNanoseconds) / 1_000_000
            let n = nfds_t(sources.count)
            let ready = poll(&sources, n, Int32(min(ms + 1, 100)))
            if ready < 0 && errno == EINTR { continue }
            guard ready >= 0 else { throw Failure("Cannot poll the ORAS response.") }
            for i in sources.indices where sources[i].revents != 0 {
                let length = i == 0 ? buffer.count : min(buffer.count, limit + 1 - result.count)
                let count = read(sources[i].fd, &buffer, length)
                if count < 0 && errno == EINTR { continue }
                guard count >= 0 else { throw Failure("Cannot read the ORAS response.") }
                if count == 0 { sources[i].fd = -1; continue }
                if i == 0 {
                    diagnostic.append(buffer, count: min(count, 8192 - diagnostic.count))
                } else {
                    guard result.count + count <= limit else { throw Failure("The registry response exceeds the requested size.") }
                    result.append(buffer, count: count)
                }
            }
        }
        return (result, String(decoding: diagnostic, as: UTF8.self))
    }
}
