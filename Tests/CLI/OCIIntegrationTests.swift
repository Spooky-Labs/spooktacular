import Foundation
import Synchronization
import Testing
import Virtualization
@testable import SpookCore

/// Test the actual CLI, XPC, archive, digest and clone paths without talking to a public registry.
private final class MemoryRegistry: OCITransport {
    let contents = Mutex([String: Data]())

    func fetchManifest(_ reference: String) throws -> Data {
        guard let data = contents.withLock({ $0[reference] }) else { throw Failure("Missing manifest.") }
        return data
    }

    func pushManifest(_ data: Data, to reference: String) throws {
        let repository = try OCIReference(reference).repository
        contents.withLock {
            $0[reference] = data
            $0[repository + "@" + OCIImage.digest(data)] = data
        }
    }

    func fetchBlob(_ digest: String, size: Int, repository: String) throws -> Data {
        guard let data = contents.withLock({ $0[digest] }) else { throw Failure("Missing blob.") }
        return data
    }

    func pushBlob(_ data: Data, digest: String, repository: String) throws {
        #expect(OCIImage.digest(data) == digest)
        contents.withLock { $0[digest] = data }
    }
}

@Suite("Registry image commands", .timeLimit(.minutes(2)))
struct OCIIntegrationTests {
    @Test(arguments: ["ghcr.io/team/mac:v1", "123456789012.dkr.ecr.us-west-2.amazonaws.com/ci:27.1",
                      "us-central1-docker.pkg.dev/project/repo/mac:stable", "harbor.example:5443/x/code:v1"])
    func qualifiedReferences(_ name: String) async throws {
        let tag = try OCIReference(name, pushing: true)
        let digest = OCIImage.digest(Data("test".utf8))
        let pinned = try OCIReference(tag.repository + "@" + digest)
        #expect(pinned.digest == digest)
        #expect(throws: Failure.self) { try OCIReference(pinned.value, pushing: true) }
        var cli = testCLI()
        cli.registryTransport = { Issue.record("Unexpected registry transfer"); return MemoryRegistry() }
        cli.output = { #expect($0.contains("Would")) }
        try await cli.perform(["--dry-run", "image", "push", "base", name])
        try await cli.perform(["--dry-run", "image", "pull", pinned.value])
        try await cli.perform(["--dry-run", "create", "ci", "--from", name])
    }

    @Test(arguments: ["https://example.org/team/mac:v1", "example.org/team/mac", "example.org/a:b@sha256:00",
                      "example.org:0/team/mac:x", "example.org/a:@tag", "example.org/a b:x", "u:p@host.org/a:x",
                      "example.org/Upper:x", "example.org/a//b:c", "-f.host/repo:latest",
                      "example.org/a/../x:v", "example.org/a:tag?sig=abc", "example.org/a:x\n"])
    func invalidReferencesNeverContactRegistry(_ name: String) {
        #expect(throws: Failure.self) { try OCIReference(name) }
    }

    @Test func manifestAndLayerTampering() async throws {
        let registry = MemoryRegistry()
        let name = "example.org/team/mac:v1"
        let image = OCIImage(transport: registry, reference: try OCIReference(name))
        let archive = try registryTransferFile()
        defer { try? archive.close() }
        let input = Data(repeating: 0x61, count: 128 * 1024)
        try archive.write(contentsOf: input)
        let digest = try await image.publish(archive) { _ in }
        let pinned = try OCIReference(image.reference.repository + "@" + digest)
        let immutable = OCIImage(transport: registry, reference: pinned)
        let (manifest, _) = try await immutable.resolve()
        let layer = try #require(manifest.layers.first)
        #expect(layer.mediaType == OCIImage.compressedType)
        let bytes = try registry.fetchBlob(layer.digest, size: layer.size, repository: pinned.repository)
        #expect(try OCIImage.inflate(bytes, length: input.count) == input)
        #expect(throws: Failure.self) { try OCIImage.inflate(bytes, length: input.count - 1) }
        #expect(throws: Failure.self) { try OCIImage.inflate(bytes + Data([0]), length: input.count) }
        #expect(throws: Failure.self) { try OCIImage.inflate(bytes.dropLast(), length: input.count) }
        registry.contents.withLock {
            $0[pinned.value]?.append(0x20)
            $0[layer.digest] = Data(count: layer.size)
        }
        await #expect(throws: Failure.self) { try await immutable.resolve() }
        var cli = testCLI()
        cli.registryTransport = { registry }
        cli.transport = { request, file, _ in
            #expect(request.command == .templateImport && file == nil)
            return Response()
        }
        let failure = try await #require(throws: Failure.self) { try await cli.perform(["image", "pull", name]) }
        #expect(failure.localizedDescription.contains("digest mismatch"))
        registry.contents.withLock { $0[name] = Data(#"{"schemaVersion":2,"layers":[]}"#.utf8) }
        await #expect(throws: Failure.self) { try await image.resolve() }
    }

    @Test @MainActor func transferAcrossLibraries() async throws {
        try await roundTrip(transport: MemoryRegistry(), repository: "registry.example.org/build/linux")
    }

    @Test("Launch profiles pin the receiving Mac's template ID, even across a reimport", .tags(.storage))
    @MainActor func launchFromImportedTemplate() async throws {
        let host = try Host([])
        let endpoint = host.listener.endpoint
        let registry = MemoryRegistry()
        let archive = try registryTransferFile()
        defer { try? archive.close() }
        let seed = host.root.appendingPathComponent("seed")
        try FileManager.default.createDirectory(at: seed, withIntermediateDirectories: false)
        try Disks.create(seed.appendingPathComponent("disk.img"), size: gib)
        _ = try VZEFIVariableStore(creatingVariableStoreAt: seed.appendingPathComponent("efi-vars"))
        let vm = Machine(name: "seed", guest: .linux, user: "builder", cpus: 2, memory: 2 * gib,
                         disk: gib, mac: "02:00:00:00:00:01", subnet: "192.168.64", firstBoot: false)
        try VMArchive.write(machine: vm, directory: seed, to: archive)
        let ref = try OCIReference("registry.example.org/build/linux:approved")
        let digest = try await OCIImage(transport: registry, reference: ref).publish(archive) { @Sendable _ in }
        let pinned = try OCIReference(ref.repository + "@" + digest)
        @Sendable func pull() async throws -> RegistryTemplate {
            try await Task.detached {
                var cli = testCLI()
                cli.registryTransport = { registry }
                cli.transport = { request, file, _ in
                    try exchange(request, image: file, over: NSXPCConnection(listenerEndpoint: endpoint), timeout: .now() + 30)
                }
                return try await cli.resolveTemplate(pinned)
            }.value
        }
        let image = try await pull()
        let runtime = ConnectRuntime(root: host.root) { request, deadline in
            try await exchangeAsync(request, over: NSXPCConnection(listenerEndpoint: endpoint), deadline: deadline)
        }
        let enrollment = ServerConnection(endpoint: "https://localhost", runtime: runtime)
        let config = #"{"ci":{"kind":"launch","image":"\#(pinned.value)","os":"linux","diskGiB":1}}"#
        try Data(config.utf8).write(to: host.root.appendingPathComponent("profiles.json"))
        let profiles = try await ServerConnection.materialize(enrollment.profiles()) { @Sendable reference in
            #expect(reference.digest == digest)
            return try await pull()
        }
        let profile = try #require(profiles["ci"])
        #expect(profile.instance == image.instanceID)
        var launch = Spooktacular_Server_V1alpha1_LaunchConfiguration()
        launch.os = "linux"
        launch.diskBytes = gib
        launch.memoryBytes = 3 * gib
        launch.vcpus = 2
        let worker = try await runtime.provision(profile, launch: launch)
        #expect(worker.template == image.template && worker.imageDigest == digest)
        #expect(worker.memory == launch.memoryBytes && worker.ephemeral == true)
        try await host.call(Request(command: .templateRemove, name: image.template, force: true))
        let replacement = try await pull()
        #expect(replacement.instanceID != image.instanceID && replacement.digest == digest)
        let failure = try await #require(throws: Failure.self) { try await runtime.provision(profile, launch: launch) }
        #expect(failure.localizedDescription.contains("instance changed"))
        #expect(try await runtime.inventory().map(\.machine.instanceID) == [worker.instanceID])
    }

    @Test func layerCacheEvictsOnlyChunksAndRejectsDamagedBytes() throws {
        #expect(try OCILayerCache.configured(environment: ["SPOOK_OCI_CACHE_GIB": "0"]) == nil)
        #expect(throws: Failure.self) { try OCILayerCache.configured(environment: ["SPOOK_OCI_CACHE_GIB": "-1"]) }
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let cache = try OCILayerCache(directory: root, limit: 5)
        let keep = root.appendingPathComponent("unrelated")
        try Data([0]).write(to: keep)
        let a = Data("first".utf8)
        let b = Data("other".utf8)
        let first = OCIImage.Descriptor(a, type: OCIImage.rawType)
        let other = OCIImage.Descriptor(b, type: OCIImage.rawType)
        try cache.store(a, digest: first.digest)
        #expect(cache.read(first) == a)
        try cache.store(b, digest: other.digest)
        #expect(cache.read(first) == nil)
        #expect(cache.read(other) == b)
        try a.write(to: root.appendingPathComponent(String(other.digest.dropFirst(7))))
        #expect(cache.read(other) == nil)
        #expect(try Data(contentsOf: keep) == Data([0]))
    }

    @Test func retaggedImageDownloadsOnlyChangedChunks() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let cache = try OCILayerCache(directory: root, limit: gib)
        let registry = MemoryRegistry()
        let image = OCIImage(transport: registry, reference: try OCIReference("registry.example.org/build:stable"))
        let file = try registryTransferFile()
        let copy = try registryTransferFile()
        defer { try? file.close(); try? copy.close() }
        let boundary = UInt64(OCIImage.chunkSize)
        try file.seek(toOffset: boundary - 1)
        try file.write(contentsOf: Data([0xff, 1]))
        let old = try await image.publish(file) { _ in }
        let (manifest, _) = try await image.resolve()
        #expect(manifest.layers.count == 2)
        try await image.download(manifest, to: copy, cache: cache) { _ in }
        try file.seek(toOffset: boundary)
        try file.write(contentsOf: Data([2]))
        let new = try await image.publish(file) { _ in }
        let (changed, resolved) = try await image.resolve()
        #expect(old != new && new == resolved)
        let oldRef = try OCIReference(image.reference.repository + "@" + old)
        let original = try await OCIImage(transport: registry, reference: oldRef).resolve()
        #expect(original.digest == old)
        #expect(original.manifest.layers.last?.digest != changed.layers.last?.digest)
        let same = try #require(changed.layers.first)
        #expect(same.digest == manifest.layers.first?.digest)
        _ = registry.contents.withLock { $0.removeValue(forKey: same.digest) }
        // The registry cannot supply the shared layer. This pull must verify and reuse the cached copy.
        try await image.download(changed, to: copy, cache: cache) { _ in }
        try copy.seek(toOffset: boundary - 1)
        #expect(try copy.readToEnd() == Data([0xff, 2]))
    }

    /// Opt in with a disposable registry bound to 127.0.0.1, never an external registry.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SPOOK_TEST_REGISTRY_PORT"] != nil))
    @MainActor func liveORAS() async throws {
        let port = try #require(ProcessInfo.processInfo.environment["SPOOK_TEST_REGISTRY_PORT"].flatMap(UInt16.init))
        let transport = try ORASTransport(plaintextForLoopback: true)
        try await roundTrip(transport: transport, repository: "127.0.0.1:\(port)/test/\(UUID().uuidString.lowercased())")
    }

    @MainActor private func roundTrip(transport: any OCITransport, repository: String) async throws {
        let source = try Host([])
        let target = try Host([])
        try await source.importLinuxFixture()
        try await source.call(Request(command: .templateCreate, name: "dev", source: "base"))
        let origin = source.listener.endpoint
        let destination = target.listener.endpoint
        let tag = repository + ":candidate"
        // The command line waits synchronously. Leave the main actor free to answer the XPC request.
        let pulled: RegistryTemplate = try await Task.detached {
            func invoke(_ endpoint: NSXPCListenerEndpoint, _ args: [String], offline: Bool = false) async throws -> Data {
                var cli = testCLI()
                cli.settings.environment["SPOOK_USER"] = "wrong-user"
                cli.registryTransport = {
                    guard !offline else { throw Failure("Tried to fetch a cached digest.") }
                    return transport
                }
                cli.transport = { request, file, _ in
                    let connection = NSXPCConnection(listenerEndpoint: endpoint)
                    return try exchange(request, image: file, over: connection, timeout: .now() + 30)
                }
                var output = ""
                cli.output = { output += $0 }
                try await cli.perform(["--json"] + args)
                return Data(output.utf8)
            }
            let push = ["image", "push", "base", tag, "--allow-prepared"]
            let published = try await invoke(origin, push)
            #expect(try await invoke(origin, push) == published)
            let info = try JSONDecoder().decode([String: String].self, from: published)
            let pinned = try #require(info["reference"])
            let result = try JSONDecoder().decode(RegistryTemplate.self, from: await invoke(destination, ["image", "pull", tag]))
            #expect(result.reference == pinned && !result.cached)
            #expect(result.digest == info["digest"])
            let repeated = try await invoke(destination, ["image", "pull", pinned], offline: true)
            #expect(try JSONDecoder().decode(RegistryTemplate.self, from: repeated).cached)
            let clone = try await invoke(destination, ["create", "worker", "--from", pinned, "--ephemeral"], offline: true)
            let child = try JSONDecoder().decode(Status.self, from: clone)
            #expect(child.machine.instanceID != result.instanceID)
            #expect(child.machine.imageDigest == result.digest)
            #expect(child.machine.guest == .linux && child.machine.ephemeral == true)
            #expect(child.machine.user == "developer")
            _ = try await invoke(destination, ["template", "rm", result.template, "--yes"])
            _ = try await invoke(destination, ["create", "second", "--from", pinned])
            return result
        }.value
        let first = try await target.status("worker").machine
        let second = try await target.status("second").machine
        #expect(first.mac != second.mac && first.subnet != second.subnet)
        #expect(second.imageDigest == pulled.digest)
        let original = try Data(contentsOf: source.root.appendingPathComponent("machines/dev/disk.img"))
        let imported = try Data(contentsOf: target.root.appendingPathComponent("machines/second/disk.img"))
        #expect(imported == original)
    }
}
