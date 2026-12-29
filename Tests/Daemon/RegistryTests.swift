import Foundation
import Testing
@testable import SpookCore

extension DaemonTests {
    private func cacheRequest() -> Request {
        let digest = "sha256:" + String(repeating: "a", count: 64)
        return Request(command: .templateImport, name: OCIDigest.templateName(digest), imageDigest: digest)
    }

    @Test("A transferred template keeps its disk stack but receives local identities", .tags(.storage))
    func registryRoundTrip() async throws {
        let source = try Host([])
        try await source.importLinuxFixture()
        try await source.call(Request(command: .templateCreate, name: "dev", source: "base"))
        try await source.call(Request(command: .create, name: "patched", guest: .linux, source: "base"))
        try await source.call(Request(command: .templateCreate, name: "patched", source: "gold"))
        let original = try await source.status("patched").machine
        let archive = try registryTransferFile()
        defer { try? archive.close() }
        var export = Request(command: .templateExport, name: "gold")
        let missingConsent = try await #require(throws: Failure.self) { try await source.call(export, image: archive) }
        #expect(missingConsent.localizedDescription.contains("--allow-prepared"))
        #expect(try archive.seekToEnd() == 0)
        export.force = true
        try await source.call(export, image: archive)

        let target = try Host([])
        let request = cacheRequest()
        #expect(try await target.call(request).machines.isEmpty)
        async let first = target.call(request, image: archive)
        async let second = target.call(request, image: archive)
        let (result, parallel) = try await (first, second)
        let base = try #require(result.machines.first?.machine)
        let pin = try #require(base.instanceID)
        #expect(parallel.machines.first?.machine.instanceID == pin)
        #expect(pin != original.instanceID)
        #expect(base.name == request.name && base.template == nil)
        #expect(base.mac != original.mac && base.ip != original.ip)
        #expect(base.imageDigest == request.imageDigest)
        #expect(base.disk == original.disk && base.layers == 1)
        #expect(base.guest == .linux && !base.firstBoot)
        #expect(try await target.call(request, image: archive).machines.first?.machine.instanceID == pin)

        var collision = request
        collision.imageDigest = "sha256:" + String(repeating: "a", count: 63) + "b"
        await #expect(throws: Failure.self) { try await target.call(collision, image: archive) }
        #expect(try await target.call(request).machines.first?.machine.instanceID == pin)
        let clone = Request(command: .create, name: "child", guest: .linux, disk: base.disk, source: request.name,
                            expectedInstance: pin, protocolVersion: guardedRequestVersion)
        let created = try await target.call(clone)
        let child = try #require(created.machines.first?.machine)
        #expect(child.imageDigest == request.imageDigest && child.layers == 2)
        #expect(child.mac != base.mac && child.ip != base.ip && child.instanceID != pin)
        try await target.call(Request(command: .templateRemove, name: request.name, force: true))
        await #expect(throws: Failure.self) {
            try await target.call(Request(command: .templateCreate, name: "child", source: request.name))
        }
        let disks = try await target.call(Request(command: .diskInspect, name: "child"))
        #expect(disks.disks?.count == 3)
        let replacement = try await target.call(request, image: archive)
        #expect(replacement.machines.first?.machine.instanceID != pin)
        var stale = clone
        stale.name = "other"
        let refusal = try await #require(throws: Failure.self) { try await target.call(stale) }
        #expect(refusal.localizedDescription.contains("instance changed"))
    }

    @Test("A manifest name must match a complete digest", .tags(.storage))
    func registryLookupRequiresFullDigest() async throws {
        let host = try Host([])
        var request = cacheRequest()
        request.imageDigest = "sha256:" + String(repeating: "a", count: 48)
        await #expect(throws: Failure.self) { try await host.call(request) }
        request.imageDigest = "sha256:" + String(repeating: "b", count: 64)
        await #expect(throws: Failure.self) { try await host.call(request) }
    }

    @Test("An archive describing the wrong disk capacity leaves no partial entry", .tags(.storage))
    func registryRejectsWrongCapacity() async throws {
        let host = try Host([])
        try await host.importLinuxFixture()
        let archive = try registryTransferFile()
        defer { try? archive.close() }
        let wrong = Machine(name: "bad", guest: .linux, user: "builder", cpus: 2, memory: 4 * gib,
                            disk: gib, mac: "02:00:00:00:00:01", subnet: "192.168.64", firstBoot: false)
        try VMArchive.write(machine: wrong, directory: host.manager.folder("dev"), to: archive)
        let failure = try await #require(throws: Failure.self) { try await host.call(cacheRequest(), image: archive) }
        #expect(failure.localizedDescription.contains("disk capacity"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: host.manager.templates.path).isEmpty)
        #expect(try await host.call(cacheRequest()).machines.isEmpty)
    }

    @Test("The service never exports into a named operator file", .tags(.storage))
    func registryRequiresAnonymousDescriptor() async throws {
        let host = try Host([])
        try await host.importLinuxFixture()
        try await host.call(Request(command: .templateCreate, name: "dev", source: "gold"))
        let path = host.root.appendingPathComponent("named-output")
        try Data().write(to: path)
        let file = try FileHandle(forUpdating: path)
        defer { try? file.close() }
        let request = Request(command: .templateExport, name: "gold", force: true)
        let failure = try await #require(throws: Failure.self) { try await host.call(request, image: file) }
        #expect(failure.localizedDescription.contains("anonymous regular file"))
        #expect(try file.seekToEnd() == 0)
    }

    @Test("Legacy and staged macOS templates need explicit consent", .tags(.storage), arguments: [nil, true] as [Bool?])
    func registryRequiresReview(_ staged: Bool?) async throws {
        var vm = sample(firstBoot: true)
        vm.stagedUserData = staged
        let host = try Host([vm])
        try await host.call(Request(command: .templateCreate, name: "dev", source: "gold"))
        let file = try registryTransferFile()
        defer { try? file.close() }
        let request = Request(command: .templateExport, name: "gold")
        let failure = try await #require(throws: Failure.self) { try await host.call(request, image: file) }
        #expect(failure.localizedDescription.contains("--allow-prepared"))
        #expect(try file.seekToEnd() == 0)
    }

    @Test("An export with offline keys is refused even with explicit consent", .tags(.storage))
    func registryRejectsOfflineKeys() async throws {
        let host = try Host()
        try await host.call(Request(command: .templateCreate, name: "dev", source: "gold"))
        var record = sample(firstBoot: true)
        record.account = Account(remoteLogin: true, autoLogin: false, offlineKeys: true)
        try MachineFiles.save(record, to: host.manager.templates.appendingPathComponent("gold"))
        let file = try registryTransferFile()
        defer { try? file.close() }
        let request = Request(command: .templateExport, name: "gold", force: true)
        let failure = try await #require(throws: Failure.self) { try await host.call(request, image: file) }
        #expect(failure.localizedDescription.contains("offline SSH keys"))
        #expect(try file.seekToEnd() == 0)
    }
}
