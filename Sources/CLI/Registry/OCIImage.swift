import CryptoKit
import Foundation
import zlib

protocol OCITransport: Sendable {
    func fetchManifest(_ reference: String) async throws -> Data
    func pushManifest(_ data: Data, to reference: String) async throws
    func fetchBlob(_ digest: String, size: Int, repository: String) async throws -> Data
    func pushBlob(_ data: Data, digest: String, repository: String) async throws
}

/// A VM artifact uses an OCI image manifest. Each layer covers the next 128 MiB
/// of the anonymous archive, except the last. Bounded chunks keep RAM independent of disk size.
struct OCIImage: Sendable {
    static let defaultConcurrency = 2
    static let maxManifestSize = 4 << 20
    static let chunkSize = 128 << 20
    static let manifestType = "application/vnd.oci.image.manifest.v1+json"
    static let artifactType = "application/vnd.spooktacular.vm.v1"
    static let configType = "application/vnd.spooktacular.vm.config.v1+json"
    static let rawType = "application/vnd.spooktacular.vm.chunk.v1"
    static let compressedType = rawType + "+zlib"

    let transport: any OCITransport
    let reference: OCIReference

    let concurrency: Int

    init(transport: any OCITransport, reference: OCIReference, concurrency: Int = Self.defaultConcurrency) {
        self.transport = transport
        self.reference = reference
        self.concurrency = min(8, max(1, concurrency))
    }

    struct Progress {
        let total: Int
        let archiveBytes: Int
        var completed = 0
        var processedBytes = 0
        var cacheHits = 0
        let start = ContinuousClock.now

        mutating func finish(_ index: Int, cached: Bool = false) {
            completed += 1
            processedBytes += min(chunkSize, archiveBytes - index * chunkSize)
            if cached { cacheHits += 1 }
        }
    }

    struct Descriptor: Codable {
        let mediaType: String
        let digest: String
        let size: Int

        init(_ data: Data, type: String) {
            mediaType = type
            digest = OCIImage.digest(data)
            size = data.count
        }

        func check(limit: Int) throws {
            guard OCIDigest.valid(digest), size > 0, size <= limit else {
                throw Failure("Invalid OCI descriptor size or digest.")
            }
        }
    }

    struct Manifest: Codable {
        let schemaVersion: Int
        let mediaType: String
        let artifactType: String
        let config: Descriptor
        let layers: [Descriptor]

        func validate() throws {
            guard schemaVersion == 2, mediaType == manifestType, artifactType == OCIImage.artifactType,
                  config.mediaType == configType, !layers.isEmpty,
                  layers.count <= Int(VMArchive.maxBytes) / chunkSize else {
                throw Failure("Expected a Spooktacular v1 VM image. Other OCI artifacts cannot be used as templates.")
            }
            try config.check(limit: 1024)
            var sizes = [String: Int]()
            for layer in layers {
                guard layer.mediaType == rawType || layer.mediaType == compressedType else {
                    throw Failure("Unsupported VM layer type.")
                }
                try layer.check(limit: chunkSize)
                if let size = sizes.updateValue(layer.size, forKey: layer.digest), size != layer.size {
                    throw Failure("Inconsistent OCI blob size.")
                }
            }
        }
    }

    private struct Config: Codable {
        let archiveBytes: UInt64
    }

    static func digest(_ data: Data) -> String {
        "sha256:" + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Read and compress in archive order. Only immutable blobs cross task boundaries.
    /// Keep one descriptor per position even when several positions use the same blob.
    func publish(_ file: FileHandle, progress: (Progress) -> Void) async throws -> String {
        let total = try file.seekToEnd()
        guard reference.digest == nil, total > VMArchive.headerBytes, total <= VMArchive.maxBytes else {
            throw Failure("Expected a tagged destination and a valid VM archive.")
        }
        try file.seek(toOffset: 0)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let config = try encoder.encode(Config(archiveBytes: total))
        let count = (Int(total) + Self.chunkSize - 1) / Self.chunkSize
        var status = Progress(total: count, archiveBytes: Int(total))
        var layers = [Descriptor]()
        var sent = Set<String>()
        try await withThrowingTaskGroup(of: Int.self) { group in
            var active = 0
            for index in 0..<count {
                try Task.checkCancellation()
                if active == concurrency, let completed = try await group.next() {
                    active -= 1
                    status.finish(completed)
                    progress(status)
                }
                let (blob, descriptor) = try autoreleasepool {
                    let length = min(Self.chunkSize, Int(total) - index * Self.chunkSize)
                    guard let data = try file.read(upToCount: length), data.count == length else {
                        throw Failure("Incomplete template export.")
                    }
                    if let compressed = Self.compress(data) {
                        return (compressed, Descriptor(compressed, type: Self.compressedType))
                    }
                    return (data, Descriptor(data, type: Self.rawType))
                }
                layers.append(descriptor)
                guard sent.insert(descriptor.digest).inserted else {
                    status.finish(index)
                    progress(status)
                    continue
                }
                active += 1
                group.addTask {
                    try Task.checkCancellation()
                    try await transport.pushBlob(blob, digest: descriptor.digest, repository: reference.repository)
                    return index
                }
            }
            for try await index in group {
                status.finish(index)
                progress(status)
            }
        }
        try Task.checkCancellation()
        let descriptor = Descriptor(config, type: Self.configType)
        try await transport.pushBlob(config, digest: descriptor.digest, repository: reference.repository)
        let manifest = Manifest(schemaVersion: 2, mediaType: Self.manifestType, artifactType: Self.artifactType,
                                config: descriptor, layers: layers)
        let bytes = try encoder.encode(manifest)
        guard bytes.count <= Self.maxManifestSize else { throw Failure("OCI manifest is too large.") }
        try Task.checkCancellation()
        try await transport.pushManifest(bytes, to: reference.value)
        return Self.digest(bytes)
    }

    /// Resolve a mutable tag exactly once. Content requests below use only immutable digests.
    func resolve() async throws -> (manifest: Manifest, digest: String) {
        let data = try await transport.fetchManifest(reference.value)
        guard data.count <= Self.maxManifestSize else { throw Failure("OCI manifest is too large.") }
        let digest = Self.digest(data)
        if let expected = reference.digest, digest != expected { throw Failure("OCI manifest digest mismatch.") }
        guard let manifest = try? JSONDecoder().decode(Manifest.self, from: data) else {
            throw Failure("The registry did not return a Spooktacular image manifest.")
        }
        try manifest.validate()
        return (manifest, digest)
    }

    private func verifiedBlob(_ descriptor: Descriptor) async throws -> Data {
        let data = try await transport.fetchBlob(descriptor.digest, size: descriptor.size, repository: reference.repository)
        guard descriptor.size == data.count, descriptor.digest == Self.digest(data) else {
            throw Failure("OCI blob size or digest mismatch. No template was imported.")
        }
        return data
    }

    func archiveSize(_ manifest: Manifest) async throws -> Int {
        try manifest.validate()
        let config = try await verifiedBlob(manifest.config)
        guard let total = try? JSONDecoder().decode(Config.self, from: config).archiveBytes,
              total > VMArchive.headerBytes, total <= VMArchive.maxBytes,
              manifest.layers.count == (Int(total) + Self.chunkSize - 1) / Self.chunkSize else {
            throw Failure("Invalid OCI VM archive length.")
        }
        return Int(total)
    }

    /// Fetch each digest once. A single writer restores verified chunks at their
    /// original offsets, even when the network completes out of order.
    func download(_ manifest: Manifest, to file: FileHandle, cache: OCILayerCache? = nil,
                  progress: (Progress) -> Void) async throws {
        let total = try await archiveSize(manifest)
        let layers = manifest.layers
        let positions = Dictionary(grouping: layers.indices, by: { layers[$0].digest })
        var unique = layers.indices.filter { positions[layers[$0].digest]?.first == $0 }.makeIterator()
        var status = Progress(total: layers.count, archiveBytes: total)
        let zeros = Data(count: 1 << 20)
        try file.truncate(atOffset: 0)
        try file.truncate(atOffset: UInt64(total))
        try await withThrowingTaskGroup(of: (Descriptor, Data, Bool).self) { group in
            func enqueue(_ index: Int) {
                let descriptor = layers[index]
                group.addTask {
                    try Task.checkCancellation()
                    if let hit = cache?.read(descriptor) { return (descriptor, hit, true) }
                    return (descriptor, try await verifiedBlob(descriptor), false)
                }
            }
            for _ in 0..<concurrency {
                if let index = unique.next() { enqueue(index) }
            }
            while let (descriptor, blob, hit) = try await group.next() {
                try Task.checkCancellation()
                if !hit { try? cache?.store(blob, digest: descriptor.digest, reserve: UInt64(2 * total - status.processedBytes)) }
                for index in positions[descriptor.digest, default: []] {
                    try Task.checkCancellation()
                    let offset = index * Self.chunkSize
                    let length = min(Self.chunkSize, total - offset)
                    let layer = layers[index]
                    try autoreleasepool {
                        let data = layer.mediaType == Self.rawType ? blob : try Self.inflate(blob, length: length)
                        guard data.count == length else { throw Failure("Unexpected VM layer length.") }
                        try VMArchive.requireSpace(on: file, for: UInt64(length))
                        for start in stride(from: 0, to: length, by: zeros.count) {
                            let page = data[start..<min(start + zeros.count, length)]
                            if page != zeros.prefix(page.count) {
                                try file.seek(toOffset: UInt64(offset + start))
                                try file.write(contentsOf: page)
                            }
                        }
                    }
                    status.finish(index, cached: hit)
                    progress(status)
                }
                if let index = unique.next() { enqueue(index) }
            }
        }
        try Task.checkCancellation()
        try file.seek(toOffset: 0)
    }

    /// Independent zlib streams keep each layer verifiable and bound memory during decompression.
    static func compress(_ data: Data) -> Data? {
        guard data.count > 1 else { return nil }
        var length = compressBound(UInt(data.count))
        var output = Data(count: Int(length))
        let status = output.withUnsafeMutableBytes { destination in
            data.withUnsafeBytes { source in
                compress2(destination.bindMemory(to: UInt8.self).baseAddress, &length,
                          source.bindMemory(to: UInt8.self).baseAddress, UInt(source.count), Z_BEST_SPEED)
            }
        }
        guard status == Z_OK, length < data.count else { return nil }
        output.count = Int(length)
        return output
    }

    static func inflate(_ data: Data, length: Int) throws -> Data {
        guard !data.isEmpty, length > 0, length <= chunkSize else { throw Failure("Invalid compressed VM layer.") }
        var output = Data(count: length)
        var written = UInt(length)
        var consumed = UInt(data.count)
        let status = output.withUnsafeMutableBytes { destination in
            data.withUnsafeBytes { source in
                uncompress2(destination.bindMemory(to: UInt8.self).baseAddress, &written,
                            source.bindMemory(to: UInt8.self).baseAddress, &consumed)
            }
        }
        guard status == Z_OK, written == length, consumed == data.count else {
            throw Failure("Invalid compressed VM layer or decompressed size.")
        }
        return output
    }
}
