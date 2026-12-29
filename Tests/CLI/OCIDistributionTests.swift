import Foundation
import Testing
@testable import SpookCore

/// Inject a failed layer and complete requests out of order without network dependencies.
private actor DistributionRegistry: OCITransport {
    var blobs = [String: Data]()
    var manifest: Data?
    var requests = [String: Int]()
    var failing: String?
    var peak = 0
    var active = 0
    var rejectUploads = false

    func fail(_ digest: String?) { failing = digest }
    func reject() { rejectUploads = true }

    func pushBlob(_ data: Data, digest: String, repository: String) async throws {
        if rejectUploads { throw Failure("Upload refused.") }
        blobs[digest] = data
    }

    func pushManifest(_ data: Data, to reference: String) { manifest = data }
    func fetchManifest(_ reference: String) throws -> Data { try #require(manifest) }

    func fetchBlob(_ digest: String, size: Int, repository: String) async throws -> Data {
        requests[digest, default: 0] += 1
        active += 1
        peak = max(peak, active)
        defer { active -= 1 }
        if failing == digest {
            try await Task.sleep(for: .milliseconds(250))
            throw Failure("Download interrupted.")
        }
        return try #require(blobs[digest])
    }
}

@Suite("OCI distribution", .timeLimit(.minutes(5)))
struct OCIDistributionTests {
    private let tag = "example.org/team/mac:stable"

    @Test func interruptedPullReusesVerifiedLayersAndRestoresSparseOffsets() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = try OCILayerCache(directory: root, limit: gib)
        let registry = DistributionRegistry()
        let image = OCIImage(transport: registry, reference: try OCIReference(tag), concurrency: 2)
        let source = try registryTransferFile()
        let dest = try registryTransferFile()
        defer { try? source.close(); try? dest.close() }
        let stride = UInt64(OCIImage.chunkSize)
        for (index, byte) in [1, 2, 1, 3].enumerated() {
            try source.seek(toOffset: UInt64(index) * stride)
            try source.write(contentsOf: Data([UInt8(byte)]))
        }
        let digest = try await image.publish(source) { _ in }
        let (manifest, _) = try await image.resolve()
        let first = manifest.layers[0].digest
        let last = manifest.layers[3].digest
        #expect(first == manifest.layers[2].digest)
        await registry.fail(first)
        await #expect(throws: Failure.self) { try await image.download(manifest, to: dest, cache: cache) { _ in } }
        #expect(await registry.peak == 2)
        #expect(try cache.summary().layers >= 1)
        await registry.fail(nil)
        var updates = [OCIImage.Progress]()
        try await image.download(manifest, to: dest, cache: cache) { updates.append($0) }
        #expect(updates.map(\.completed) == [1, 2, 3, 4])
        #expect(updates.last?.cacheHits ?? 0 >= 1)
        #expect(updates.last?.processedBytes == Int(3 * stride + 1))
        #expect(await registry.requests[first] == 2)
        #expect(await registry.requests[last] == 1)
        #expect(try dest.seekToEnd() == 3 * stride + 1)
        #expect(try await image.publish(dest) { _ in } == digest)
        let serial = OCIImage(transport: registry, reference: image.reference, concurrency: 1)
        #expect(try await serial.publish(source) { _ in } == digest)
    }

    @Test func failedUploadNeverPublishesTag() async throws {
        let registry = DistributionRegistry()
        await registry.reject()
        let image = OCIImage(transport: registry, reference: try OCIReference(tag))
        let source = try registryTransferFile()
        defer { try? source.close() }
        try source.truncate(atOffset: 1 << 20)
        await #expect(throws: Failure.self) { try await image.publish(source) { _ in } }
        #expect(await registry.manifest == nil)
    }

    @Test func inspectionReadsOnlyConfigAndRejectsBadConcurrency() async throws {
        let registry = DistributionRegistry()
        let image = OCIImage(transport: registry, reference: try OCIReference(tag))
        let source = try registryTransferFile()
        defer { try? source.close() }
        try source.truncate(atOffset: 1 << 20)
        let digest = try await image.publish(source) { _ in }
        var cli = testCLI()
        cli.registryTransport = { registry }
        var output = ""
        cli.output = { output = $0 }
        try await cli.perform(["image", "inspect", tag, "--json"])
        let info = try #require(JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any])
        #expect(info["digest"] as? String == digest)
        #expect(info["archiveBytes"] as? Int == 1 << 20)
        #expect(await registry.requests.count == 1)
        var invalid = testCLI()
        invalid.settings.environment["SPOOK_OCI_CONCURRENCY"] = "9"
        invalid.registryTransport = { Issue.record("Unexpected registry access"); return registry }
        await #expect(throws: Failure.self) { try await invalid.perform(["image", "inspect", tag]) }
    }

    @Test func pruneProtectsRecentUnrelatedAndLinkedFiles() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let cache = try OCILayerCache(directory: root, limit: 1024)
        let keep = root.appendingPathComponent("unrelated")
        try Data([42]).write(to: keep)
        let link = root.appendingPathComponent(String(repeating: "a", count: 64))
        try fm.createSymbolicLink(at: link, withDestinationURL: keep)
        for i in [0, 1] {
            let data = Data([UInt8(i)])
            let digest = OCIImage.digest(data)
            try cache.store(data, digest: digest)
            if i == 0 {
                let url = root.appendingPathComponent(String(digest.dropFirst(7)))
                try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: url.path)
            }
        }
        func report(_ args: [String]) throws -> OCILayerCache.Summary {
            var cli = testCLI()
            cli.layerCache = { cache }
            var json = ""
            cli.output = { json = $0 }
            try cli.run(["--json", "image"] + args)
            return try JSONDecoder().decode(OCILayerCache.Summary.self, from: Data(json.utf8))
        }
        #expect(try report(["prune"]).removed == false)
        #expect(try report(["prune", "--yes", "--dry-run"]).removed == false)
        #expect(try report(["cache"]).layers == 2)
        #expect(try report(["prune", "--yes", "--older-than-days", "1"]).layers == 1)
        #expect(try report(["cache"]).bytes == 1)
        #expect(try report(["prune", "--yes"]).layers == 1)
        #expect(try Data(contentsOf: link) == Data([42]))
    }

    /// Opt-in measurement against a disposable loopback registry. No guest files.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SPOOK_TEST_OCI_BENCH_PORT"] != nil))
    func localTransferMatrix() async throws {
        let port = try #require(ProcessInfo.processInfo.environment["SPOOK_TEST_OCI_BENCH_PORT"].flatMap(UInt16.init))
        let source = try registryTransferFile()
        let target = try registryTransferFile()
        defer { try? source.close(); try? target.close() }
        let random = try FileHandle(forReadingFrom: URL(fileURLWithPath: "/dev/urandom"))
        defer { try? random.close() }
        for index in 0..<8 {
            try source.seek(toOffset: UInt64(index * OCIImage.chunkSize))
            let data = try #require(try random.read(upToCount: 16 << 20))
            try source.write(contentsOf: data)
        }
        try source.truncate(atOffset: 1 << 30)
        let transport = try ORASTransport(plaintextForLoopback: true)
        for jobs in [1, 2, 4, 8] {
            // Some registries deduplicate globally. Change every blob before timing.
            for index in 0..<8 {
                try source.seek(toOffset: UInt64(index * OCIImage.chunkSize))
                try source.write(contentsOf: Data([UInt8(jobs)]))
            }
            let ref = try OCIReference("127.0.0.1:\(port)/test/\(UUID().uuidString.lowercased()):matrix")
            let image = OCIImage(transport: transport, reference: ref, concurrency: jobs)
            let start = ContinuousClock.now
            let digest = try await image.publish(source) { _ in }
            let published = ContinuousClock.now
            let (manifest, resolved) = try await image.resolve()
            #expect(resolved == digest)
            #expect(manifest.layers.count == 8)
            try await image.download(manifest, to: target) { _ in }
            let end = ContinuousClock.now
            print("OCI matrix jobs=\(jobs) push=\(start.duration(to: published)) pull=\(published.duration(to: end))")
            try source.seek(toOffset: 0)
            for _ in 0..<1024 {
                let a = try #require(try source.read(upToCount: 1 << 20))
                let b = try #require(try target.read(upToCount: 1 << 20))
                try #require(a == b)
            }
        }
    }
}
