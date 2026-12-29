import Foundation

/// No pathname or persistent scratch file crosses the operator/service boundary.
func registryTransferFile() throws -> FileHandle {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("spook-oci-\(UUID())").path
    let fd = open(path, O_CREAT | O_EXCL | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
    guard fd >= 0 else { throw Failure("Cannot create a private temporary file for the registry transfer.") }
    guard unlink(path) == 0 else {
        close(fd)
        throw Failure("Cannot unlink the registry transfer file.")
    }
    return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
}

struct RegistryTemplate: Codable {
    let reference: String
    let digest: String
    let template: String
    let instanceID: UUID
    let cached: Bool
}

extension CLI {
    func pushImage(_ options: Spook.Push) async throws {
        let reference = try OCIReference(options.reference, pushing: true)
        guard validIdentifier(options.template) else { throw Failure("Choose a local template name.", code: 2) }
        if dryRun { return try result("Would publish template \(options.template) to \(reference.value).") }
        let image = try registryImage(reference)
        let file = try registryTransferFile()
        defer { try? file.close() }
        message("Exporting \(options.template)…", .progress)
        _ = try send(Request(command: .templateExport, name: options.template, force: options.allowPrepared), image: file)
        let digest = try await image.publish(file) {
            reportLayer("Publishing", $0)
        }
        let pinned = reference.repository + "@" + digest
        if asJSON { try json(["reference": pinned, "digest": digest]) }
        else { try result("Published \(reference.value).\n\(pinned)") }
    }

    func pullImage(_ value: String) async throws {
        let reference = try OCIReference(value)
        if dryRun { return try result("Would cache \(value) as a VM template.") }
        let local = try await resolveTemplate(reference)
        if asJSON { try json(local) }
        else { try result("\(local.cached ? "Reused" : "Imported") template \(local.template).\n\(local.reference)") }
    }

    /// Probe by immutable digest so a pinned image never depends on the availability of a tag.
    func resolveTemplate(_ reference: OCIReference) async throws -> RegistryTemplate {
        func lookup(_ digest: String, file: FileHandle? = nil) throws -> RegistryTemplate? {
            let name = OCIDigest.templateName(digest)
            let reply = try send(Request(command: .templateImport, name: name, imageDigest: digest), image: file)
            guard let record = reply.machines.first?.machine else { return nil }
            guard record.name == name, record.imageDigest == digest, let id = record.instanceID else {
                throw Failure("The local template does not match the requested registry image.")
            }
            return RegistryTemplate(reference: reference.repository + "@" + digest, digest: digest,
                                    template: name, instanceID: id, cached: file == nil)
        }
        if let pinned = reference.digest, let cached = try lookup(pinned) { return cached }
        let image = try registryImage(reference)
        let (manifest, digest) = try await image.resolve()
        if reference.digest == nil, let cached = try lookup(digest) { return cached }
        let file = try registryTransferFile()
        defer { try? file.close() }
        try await image.download(manifest, to: file, cache: layerCache()) {
            reportLayer("Downloading", $0)
        }
        try Task.checkCancellation()
        message("Verifying template storage…", .progress)
        guard let local = try lookup(digest, file: file) else { throw Failure("No template returned after import.") }
        return local
    }

    private func registryImage(_ reference: OCIReference) throws -> OCIImage {
        guard let jobs = Int(settings.environment["SPOOK_OCI_CONCURRENCY"] ?? String(OCIImage.defaultConcurrency)), (1...8).contains(jobs) else {
            throw Failure("SPOOK_OCI_CONCURRENCY must be a whole number from 1 to 8.", code: 2)
        }
        return try OCIImage(transport: registryTransport(), reference: reference, concurrency: jobs)
    }

    private func reportLayer(_ action: String, _ status: OCIImage.Progress) {
        let done = status.completed
        guard done == 1 || done == status.total || done.isMultiple(of: max(status.total / 20, 1)) else { return }
        let elapsed = status.start.duration(to: .now).components
        let seconds = max(0.001, Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18)
        let speed = Double(status.processedBytes) / seconds
        let eta = Int(Double(status.archiveBytes - status.processedBytes) / speed)
        let hits = status.cacheHits > 0 ? ", \(status.cacheHits) cached" : ""
        let rate = String(format: "%.1f", speed / 1048576)
        message("\(action) \(done)/\(status.total) layers\(hits) · \(rate) MiB/s of archive · ~\(eta)s left", .progress)
    }

    func inspectImage(_ value: String) async throws {
        let reference = try OCIReference(value)
        if dryRun { return try result("Would inspect \(value).") }
        let image = try registryImage(reference)
        let (manifest, digest) = try await image.resolve()
        let bytes = try await image.archiveSize(manifest)
        let unique = Dictionary(grouping: manifest.layers, by: \.digest)
        let size = unique.values.reduce(0) { $0 + $1[0].size }
        let pinned = reference.repository + "@" + digest
        if asJSON {
            struct Summary: Encodable {
                let reference, digest: String
                let archiveBytes, layers, uniqueLayers, uniqueLayerBytes: Int
            }
            try json(Summary(reference: pinned, digest: digest, archiveBytes: bytes, layers: manifest.layers.count,
                             uniqueLayers: unique.count, uniqueLayerBytes: size))
        } else {
            try result("\(pinned)\n\(manifest.layers.count) layers (\(unique.count) unique, \(size) bytes)\nArchive: \(bytes) bytes")
        }
    }

    func reportCache(prune: Spook.ImagePrune? = nil) throws {
        let days = prune?.olderThanDays ?? 0
        guard days >= 0 else { throw Failure("Use a nonnegative number of days.", code: 2) }
        let remove = prune?.yes == true && !dryRun
        let cache = try layerCache() ?? OCILayerCache.userCache(limit: 0)
        let cutoff = days == 0 ? Date.distantFuture : Date().addingTimeInterval(-Double(days) * 86400)
        let report = try cache.summary(before: cutoff, remove: remove)
        if asJSON { return try json(report) }
        let prefix = prune == nil ? "Cached" : remove ? "Removed" : "Would remove"
        try result("\(prefix) \(report.layers) layers (\(report.bytes) bytes). Cache limit: \(report.limitBytes) bytes.")
    }
}
