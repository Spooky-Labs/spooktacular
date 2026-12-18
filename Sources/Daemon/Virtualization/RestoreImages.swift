import Foundation
import Virtualization

/// Retrieves, validates, and stages restore images for the daemon.
enum Images {
    /// Resolves Apple's latest compatible macOS build, caching a verified download if needed.
    ///
    /// - Returns: The resolved local IPSW URL.
    /// - Throws: An error for an unsupported guest release, failed transfer, or inconsistent build identifier.
    static func latest(in directory: URL) async throws -> URL {
        let image = try await VZMacOSRestoreImage.latestSupported
        guard image.operatingSystemVersion.majorVersion >= 27 else {
            throw Failure("The latest compatible macOS image does not support automatic setup.")
        }
        let destination = directory.appendingPathComponent("macOS-\(image.buildVersion).ipsw")
        if !FileManager.default.fileExists(atPath: destination.path) {
            let (temporary, response) = try await URLSession.shared.download(from: image.url, delegate: DownloadProgress())
            defer { try? FileManager.default.removeItem(at: temporary) }
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw Failure("Apple restore image download failed.")
            }
            // Virtualization checks the file extension before reading the image.
            let staged = directory.appendingPathComponent(".download-\(UUID().uuidString).ipsw")
            try FileManager.default.moveItem(at: temporary, to: staged)
            defer { try? FileManager.default.removeItem(at: staged) }
            Activity.current?(JobProgress(stage: "Verifying restore image"))
            let downloaded = try await VZMacOSRestoreImage.image(from: staged)
            guard downloaded.buildVersion == image.buildVersion else {
                throw Failure("The downloaded restore image does not match Apple's catalog.")
            }
            try Task.checkCancellation()
            try FileManager.default.moveItem(at: staged, to: destination)
        }
        // The restore service requires the physical URL even for a valid cache link.
        return destination.resolvingSymlinksInPath()
    }

    // Only read a descriptor opened by the client, never a client-supplied host path.
    /// Copies a client-supplied image from an open handle outside the main actor.
    ///
    /// - Throws: An error if the input is empty, is not a regular file, or cannot be staged.
    @concurrent static func copy(_ source: FileHandle, to destination: URL) async throws {
        var metadata = stat()
        guard fstat(source.fileDescriptor, &metadata) == 0,
              metadata.st_mode & S_IFMT == S_IFREG, metadata.st_size > 0 else {
            throw Failure("Supply a nonempty regular image file.")
        }
        guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
            throw Failure("Cannot stage the image.")
        }
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }
        var remaining = metadata.st_size
        while remaining > 0 {
            try Task.checkCancellation()
            guard let chunk = try source.read(upToCount: min(Int(remaining), 4 << 20)), !chunk.isEmpty else {
                throw Failure("Image ended before the expected size.")
            }
            try output.write(contentsOf: chunk)
            remaining -= off_t(chunk.count)
        }
        try output.synchronize()
    }
}
