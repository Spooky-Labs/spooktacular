import Foundation
import Testing
import Virtualization
@testable import SpookCore

@MainActor
private final class Runtime: GuestRuntime {
    var state = VZVirtualMachine.State.stopped
    var canPause: Bool { state == .running }
    var canResume: Bool { state == .paused }
    var canRequestStop: Bool { state == .running }
    var canStop: Bool { state == .running || state == .paused }
    var setup: VZMacGuestProvisioningOptions?
    var stopRequested = false
    var failBoot = false
    var duringBoot: (@MainActor (Runtime) async throws -> Void)?
    var duringStop: (@MainActor (Runtime) -> Void)?

    func boot(delegate: VZVirtualMachineDelegate, setup: VZMacGuestProvisioningOptions?) async throws {
        try await duringBoot?(self)
        if failBoot { throw Failure("Boot failure") }
        self.setup = setup
        state = .running
    }
    func install(from image: URL) async throws { throw Failure("Unexpected real installation") }
    func requestStop() throws { stopRequested = true }
    var failSave = false
    var crashOnSave = false
    var notifyOnCrash: (@MainActor (Runtime, Error) -> Void)?
    var failPause = false
    var pauseCount = 0
    var failStop = false
    func saveMachineStateTo(url: URL) async throws {
        if crashOnSave {
            try Data("partial".utf8).write(to: url)
            state = .error
            let error = Failure("VM process exited")
            notifyOnCrash?(self, error)
            throw error
        }
        guard state == .paused, !failSave else { throw Failure("Cannot save") }
        try Data("saved".utf8).write(to: url)
    }
    func restore(from url: URL, delegate: VZVirtualMachineDelegate) async throws {
        guard state == .stopped, try Data(contentsOf: url) == Data("saved".utf8) else { throw Failure("Bad state") }
        state = .paused
    }
    func pause() async throws {
        pauseCount += 1
        if failPause { throw Failure("Cannot pause") }
        state = .paused
    }
    func resume() async throws { state = .running }
    func stop() async throws {
        guard !failStop else { throw Failure("Cannot stop") }
        state = .stopped
        duringStop?(self)
    }
}

// Only the test listener accepts this unsigned test process. The production
// delegate's signing requirement remains mandatory for the system service.
private final class Endpoint: NSObject, NSXPCListenerDelegate {
    let service: Service
    init(_ manager: Manager) { service = Service(manager: manager, owner: geteuid()) }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.remoteObjectInterface = NSXPCInterface(with: UserDataWriter.self)
        connection.exportedInterface = NSXPCInterface(with: SpookService.self)
        connection.exportedObject = service
        connection.resume()
        return true
    }
}

@MainActor
final class Host {
    let root: URL
    fileprivate let endpoint: Endpoint
    let listener = NSXPCListener.anonymous()
    fileprivate let runtime: Runtime
    let manager: Manager

    init(_ machines: [Machine] = [sample()], validateSave: @escaping () throws -> Void = {}) throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("spook-tests-\(UUID())")
        self.root = root
        for vm in machines {
            let folder = root.appendingPathComponent("machines/\(vm.name)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(vm).write(to: folder.appendingPathComponent("config.json"))
            try Data(count: 1024 * 1024).write(to: folder.appendingPathComponent("disk.img"))
            try Data("original".utf8).write(to: folder.appendingPathComponent("auxiliary.img"))
        }
        let runtime = Runtime()
        self.runtime = runtime
        manager = try Manager(root: root, makeGuest: { _, vm in
            PreparedGuest(vm.name == "dev" ? runtime : Runtime(), validateSave: validateSave)
        }, fetchImage: { $0.appendingPathComponent("fixture.ipsw") }, routes: { [] })
        endpoint = Endpoint(manager)
        listener.delegate = endpoint
        listener.resume()
    }

    isolated deinit {
        listener.invalidate()
        try? FileManager.default.removeItem(at: root)
    }

    @discardableResult
    func call(_ request: Request, image: FileHandle? = nil) async throws -> Response {
        let connection = NSXPCConnection(listenerEndpoint: listener.endpoint)
        return try await exchangeAsync(request, image: image, over: connection, deadline: .now + .seconds(10))
    }

    func importLinuxFixture() async throws {
        let disk = try temporaryFile(String(repeating: "x", count: 1024 * 1024))
        defer { try? FileManager.default.removeItem(at: disk) }
        let image = try FileHandle(forReadingFrom: disk)
        defer { try? image.close() }
        try await call(Request(command: .create, name: "dev", guest: .linux), image: image)
    }

    func status(_ name: String = "dev") async throws -> Status {
        let response = try await call(Request(command: .inspect, name: name))
        return try #require(response.machines.first)
    }
}

// Each fixture has a real XPC listener and shares the main actor with every other host.
// Keep independent hosts out of each other's deadlines. Races within a host still run concurrently.
@MainActor
@Suite("spookd public XPC interface", .serialized)
struct DaemonTests {
    @Test func identifierBoundaries() {
        #expect(validIdentifier("a"))
        #expect(validIdentifier("guest-01_x"))
        #expect(validIdentifier(String(repeating: "a", count: 63)))
        for name in ["", "A", "0vm", "_vm", "../dev", "dev\n", "dévelop", String(repeating: "a", count: 64)] {
            #expect(!validIdentifier(name))
        }
    }


    @Test(.tags(.storage)) func failedMigrationRestoresGuestAndSnapshots() async throws {
        let h = try Host([])
        let fm = FileManager.default
        try await h.importLinuxFixture()
        try await h.call(Request(command: .snapshotCreate, name: "dev", source: "clean"))
        let record = try await h.status().machine
        let root = h.root.resolvingSymlinksInPath()
        let source = root.appendingPathComponent("machines/dev")
        let history = root.appendingPathComponent("snapshots/dev")
        let mount = LibraryLocation(url: root, volume: "fixture")
        let reader = GuestVolumeReader { _ in mount }
        let entry = GuestStorage(mount: mount, machine: record, macIdentifier: nil)
        try fm.createDirectory(at: entry.directory, withIntermediateDirectories: false)
        var attempted = false
        let failure = try await #require(throws: Failure.self) {
            try await entry.migrate(from: source, snapshots: history, reader: reader) {
                attempted = true
                #expect(!fm.fileExists(atPath: source.path))
                #expect(!fm.fileExists(atPath: history.path))
                throw Failure("Simulated registry write failure")
            }
        }
        #expect(failure.localizedDescription == "Simulated registry write failure")
        #expect(attempted)
        #expect(try MachineFiles.readRecord(source).instanceID == record.instanceID)
        #expect(try MachineFiles.readRecord(history.appendingPathComponent("clean")).instanceID == record.instanceID)
        #expect(try fm.contentsOfDirectory(atPath: entry.directory.path).isEmpty)
        try await h.call(Request(command: .snapshotRestore, name: "dev", source: "clean", force: true))
    }

    @Test(.tags(.storage)) func volumeReaderRejectsReplacedGuestAndMount() async throws {
        // Stage real files in a temporary library. Only mount resolution is simulated.
        let h = try Host([])
        try await h.importLinuxFixture()
        let root = h.root.resolvingSymlinksInPath()
        let volume = try #require(root.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString)
        let mount = LibraryLocation(url: root, volume: volume)
        let reader = GuestVolumeReader { _ in mount }
        let directory = root.appendingPathComponent("Spooktacular")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        try Disks.clone(root.appendingPathComponent("machines/dev"), to: directory.appendingPathComponent("machine"))
        let entry = try reader.readAttachment(mount, name: "dev")
        #expect(try reader.current(entry).instanceID == entry.machine.instanceID)
        let changed = GuestVolumeReader { _ in LibraryLocation(url: root, volume: "replacement") }
        #expect(throws: Failure.self) { try changed.current(entry) }
        let mismatch = changed.inspect(root.path, expected: volume)
        #expect(mismatch.mountedVolume == "replacement")
        #expect(mismatch.expectedVolume == volume)
        #expect(mismatch.failure?.contains("registered APFS volume") == true)
        #expect(!mismatch.directoryVerified && !mismatch.readable)
        let missing = GuestVolumeReader { _ in throw POSIXError(.ENOENT) }.inspect(root.path, expected: volume)
        #expect(missing.mountedVolume == nil && missing.failure != nil)
        var replacement = entry.machine
        replacement.instanceID = UUID()
        try MachineFiles.save(replacement, to: entry.folder)
        #expect(throws: Failure.self) { try reader.current(entry) }
    }

    @Test(.tags(.storage)) func mismatchedSnapshotLeavesOriginalUntouched() async throws {
        var record = sample()
        record.instanceID = UUID()
        let h = try Host([record])
        try await h.call(Request(command: .snapshotCreate, name: "dev", source: "clean"))
        var replacement = record
        replacement.instanceID = UUID()
        try MachineFiles.save(replacement, to: h.root.appendingPathComponent("snapshots/dev/clean"))
        await #expect(throws: Failure.self) {
            try await h.call(Request(command: .snapshotRestore, name: "dev", source: "clean", force: true))
        }
        #expect(try MachineFiles.readRecord(h.root.appendingPathComponent("machines/dev")).instanceID == record.instanceID)
        #expect(try await h.status().machine.instanceID == record.instanceID)
    }

    @Test(.tags(.storage)) func storageReadOnlyProbe() async throws {
        let h = try Host()
        let root = h.root.standardizedFileURL.resolvingSymlinksInPath()
        let volume = try #require(root.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString)
        let manager = try Manager(root: root, resolveMount: { _ in LibraryLocation(url: root, volume: volume) })
        let request = Request(command: .storageCheck, storageMount: "/Volumes/Test")
        let dir = root.appendingPathComponent("Spooktacular")
        let fm = FileManager.default
        await #expect(throws: Failure.self) { try await manager.handle(request, image: nil) }
        var detailed = request
        detailed.detailedStorage = true
        let missing = try await manager.handle(detailed, image: nil).storageInspection
        #expect(missing?.mountedVolume == volume)
        #expect(missing?.failure?.contains("Missing Spooktacular") == true)
        #expect(!fm.fileExists(atPath: dir.path))
        try fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let response = try await manager.handle(request, image: nil)
        #expect(response.message.contains("can read"))
        let access = try #require(response.storageInspection)
        #expect(access.serviceUID == geteuid() && access.directoryVerified && access.readable)
        #expect(access.failure == nil)
        #expect(try fm.contentsOfDirectory(atPath: dir.path).isEmpty)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
        await #expect(throws: Failure.self) { try await manager.handle(request, image: nil) }
        let unsafe = try await manager.handle(detailed, image: nil).storageInspection
        #expect(unsafe?.failure?.contains("mode 755") == true)
        #expect(unsafe?.directoryVerified == false && unsafe?.readable == false)
        for code in [POSIXErrorCode.EPERM, .EACCES] {
            #expect(StorageIO.diagnostic(POSIXError(code)).localizedDescription.contains("spookd"))
        }
    }

    @Test(.tags(.storage)) func blockedStorageDoesNotBlockUnrelatedGuest() async throws {
        let h = try Host()
        let (started, signal) = AsyncStream<Void>.makeStream()
        let gate = DispatchSemaphore(value: 0)
        let manager = try Manager(root: h.root, makeGuest: { _, _ in PreparedGuest(Runtime()) {} }, resolveMount: { _ in
            signal.yield()
            guard gate.wait(timeout: .now() + 6) == .success else { throw Failure("Blocked the VM actor") }
            throw POSIXError(.EPERM)
        })
        _ = try await manager.handle(Request(command: .run, name: "dev"), image: nil)
        let probe = Task {
            try await manager.handle(Request(command: .createPlaced, name: "new", storageMount: "/Volumes/Test"), image: nil)
        }
        var iterator = started.makeAsyncIterator()
        _ = await iterator.next()
        let info = try await manager.handle(Request(command: .info), image: nil)
        #expect(info.message.contains("online"))
        #expect(info.upgradeBlockers?.contains(where: { $0.contains("dev (running)") }) == true)
        #expect(info.upgradeBlockers?.contains(where: { $0.contains("pending work on new") }) == true)
        let list = try await manager.handle(Request(command: .ps), image: nil)
        #expect(list.machines.map(\.state) == ["running"])
        await #expect(throws: Failure.self) {
            try await manager.handle(Request(command: .create, name: "new"), image: nil)
        }
        _ = try await manager.handle(Request(command: .stop, name: "dev", force: true), image: nil)
        gate.signal()
        let failure = try await #require(throws: Failure.self) { try await probe.value }
        #expect(failure.localizedDescription.contains("denied to spookd"))
    }

    @Test(.tags(.concurrency), .timeLimit(.minutes(1))) func timedOutResultIsDiscarded() async throws {
        let gate = DispatchSemaphore(value: 0)
        defer { gate.signal() }
        let failure = try await #require(throws: Failure.self) {
            try await StorageIO.read(timeout: .milliseconds(40)) {
                _ = gate.wait(timeout: .now() + 2)
                return 1
            }
        }
        #expect(failure.localizedDescription.contains("timed out"))
    }

    @Test(.tags(.storage), arguments: ["/", "/dev/rdisk2", "/Volumes/../tmp", "/Volumes/X/sub", "/Volumes/X\n"])
    func rejectsInvalidMountBeforeFilesystemLookup(_ path: String) throws {
        let failure = try #require(throws: Failure.self) { try GuestStorage.mounted(path) }
        #expect(failure.localizedDescription.contains("under /Volumes"))
    }

    @Test(.tags(.storage)) func missingMountIsNeverCreated() throws {
        let path = "/Volumes/missing-\(UUID())"
        try #require(Request.validMount(path))
        let failure = try #require(throws: CocoaError.self) { try GuestStorage.mounted(path) }
        #expect(failure.code == .fileReadNoSuchFile)
        #expect(!FileManager.default.fileExists(atPath: path))
    }

    @Test(.tags(.storage)) func storageBoundaries() async throws {
        let h = try Host([])
        try await h.call(Request(command: .volumeCreate, name: "data", disk: gib))
        await #expect(throws: Failure.self) { try await h.call(Request(command: .storage)) }
        await #expect(throws: Failure.self) { try await h.call(Request(command: .storageDetach, name: "dev", force: true)) }
        let folder = h.root.appendingPathComponent("unsafe")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        try GuestStorage.validateFiles(folder)
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("disk.img"), withDestinationURL: h.root)
        let failure = try #require(throws: Failure.self) { try GuestStorage.validateFiles(folder) }
        #expect(failure.localizedDescription.contains("Refusing links"))
    }

    /// Opt in with two freshly mounted, disposable APFS disk images.
    @Test(.tags(.storage), .enabled(if: ProcessInfo.processInfo.environment["SPOOK_TEST_DISKS"] != nil))
    func independentAPFSVolumes() async throws {
        let suffix = try #require(ProcessInfo.processInfo.environment["SPOOK_TEST_DISKS"])
        try #require(!suffix.isEmpty && !suffix.contains("/"))
        let a = "/Volumes/SpookTestA-" + suffix
        let b = "/Volumes/SpookTestB-" + suffix
        let firstMount = try GuestStorage.mounted(a)
        let secondMount = try GuestStorage.mounted(b)
        try #require(firstMount.volume != secondMount.volume)
        let fm = FileManager.default
        let dir = "Spooktacular"
        let paths = [a, b].map { URL(fileURLWithPath: $0).appendingPathComponent(dir) }
        try #require(paths.allSatisfy { !fm.fileExists(atPath: $0.path) })
        let h = try Host([])
        let disk = try temporaryFile(String(repeating: "a", count: 1024 * 1024))
        defer {
            try? fm.removeItem(at: disk)
            for path in paths { try? fm.removeItem(at: path) }
        }
        if let model = ProcessInfo.processInfo.environment["SPOOK_TEST_MAC_MODEL"] {
            try await verifyMacStorage(on: a, directory: paths[0], model: model)
        }
        func create(_ name: String, _ path: String?) async throws {
            let file = try FileHandle(forReadingFrom: disk)
            defer { try? file.close() }
            try await h.call(Request(command: path == nil ? .create : .createPlaced, name: name,
                                     guest: .linux, storageMount: path), image: file)
        }
        try await create("dev", a)
        await #expect(throws: Failure.self) { try await create("collision", a) }
        try await create("other", nil)
        let beforeMove = try await h.status("other").machine
        try await h.call(Request(command: .snapshotCreate, name: "other", source: "before"))
        await #expect(throws: Failure.self) {
            try await h.call(Request(command: .storageMove, name: "other", dryRun: true, storageMount: b))
        }
        #expect(!fm.fileExists(atPath: paths[1].path))
        try fm.createDirectory(at: paths[1], withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let registered = try await h.call(Request(command: .storageCheck, storageMount: a + "/", detailedStorage: true))
        #expect(registered.storageInspection?.expectedVolume == firstMount.volume)
        #expect(registered.storageInspection?.readable == true)
        try await h.call(Request(command: .storageCheck, storageMount: b))
        let preview = try await h.call(Request(command: .storageMove, name: "other", dryRun: true, storageMount: b))
        #expect(preview.message.contains("Write access unverified"))
        try await h.call(Request(command: .storageMove, name: "other", force: true, storageMount: b))
        let moved = try await h.status("other").machine
        #expect(moved.mac == beforeMove.mac && moved.ip == beforeMove.ip)
        #expect(try await h.status().storageUUID == firstMount.volume)
        #expect(try await h.status("other").storageUUID == secondMount.volume)
        let usage = try await h.call(Request(command: .diskUsage))
        #expect(usage.files?.suffix(2).map(\.name) == ["storage/dev", "storage/other"])
        await #expect(throws: Failure.self) {
            try await h.call(Request(command: .run, name: "other", share: paths[0].path))
        }
        try await h.call(Request(command: .snapshotRestore, name: "other", source: "before", force: true))
        try await h.call(Request(command: .snapshotCreate, name: "dev", source: "gold"))
        try await h.call(Request(command: .snapshotRestore, name: "dev", source: "gold", force: true))
        try await h.call(Request(command: .run, name: "other"))
        await #expect(throws: Failure.self) { try await h.call(Request(command: .storageDetach, name: "other", force: true)) }
        let absent = paths[0].deletingLastPathComponent().appendingPathComponent("offline")
        try fm.moveItem(at: paths[0], to: absent)
        #expect(try await h.status().state == "unavailable")
        #expect(try await h.status("other").state == "running")
        let reopened = try Manager(root: h.root, makeGuest: { _, _ in PreparedGuest(Runtime()) {} }, routes: { [] })
        let ps = try await reopened.handle(Request(command: .ps), image: nil)
        #expect(ps.machines.map(\.state) == ["unavailable", "stopped"])
        await #expect(throws: Failure.self) { try await h.call(Request(command: .run, name: "dev")) }
        await #expect(throws: Failure.self) { try await h.call(Request(command: .rm, name: "dev", force: true)) }
        #expect(!fm.fileExists(atPath: paths[0].path))
        try fm.moveItem(at: absent, to: paths[0])
        let replaced = try Manager(root: h.root, makeGuest: { _, _ in PreparedGuest(Runtime()) {} }, routes: { [] }, resolveMount: { path in
            let mount = try GuestStorage.mounted(path)
            return path == a ? LibraryLocation(url: mount.url, volume: UUID().uuidString) : mount
        })
        let wrong = try await replaced.handle(Request(command: .storageCheck, storageMount: a, detailedStorage: true), image: nil)
        #expect(wrong.storageInspection?.expectedVolume == firstMount.volume)
        #expect(wrong.storageInspection?.directoryVerified == false && wrong.storageInspection?.readable == false)
        let result = try await replaced.handle(Request(command: .ps), image: nil)
        #expect(result.machines.map(\.state) == ["unavailable", "stopped"])
        await #expect(throws: Failure.self) {
            try await replaced.handle(Request(command: .run, name: "dev"), image: nil)
        }
        let beforeAttach = try await h.status().machine
        let original = try #require(beforeAttach.instanceID)
        try await h.call(Request(command: .storageDetach, name: "dev", force: true))
        await #expect(throws: Failure.self) { try await h.call(Request(command: .storageAttach, name: "wrong", storageMount: a)) }
        try await h.call(Request(command: .storageAttach, name: "dev", storageMount: a))
        let adopted = try await h.status().machine
        #expect(adopted.instanceID == original && adopted.mac == beforeAttach.mac && adopted.ip == beforeAttach.ip)
        try await h.call(Request(command: .templateCreate, name: "dev", source: "base"))
        try await h.call(Request(command: .rm, name: "dev", force: true))
        try await h.call(Request(command: .createPlaced, name: "dev", source: "base", storageMount: a))
        let cloned = try await h.status().machine
        #expect(try #require(cloned.instanceID) != original)
        #expect(try await h.status().machine.layers == 1)
        try await h.call(Request(command: .storageDetach, name: "dev", force: true))
        try await h.call(Request(command: .storageAttach, name: "dev", storageMount: a))
        #expect(try await h.status("other").state == "running")
        try await h.call(Request(command: .run, name: "dev"))
    }

    // Uses only Apple's restore metadata, a genuine platform identity and a blank ASIF.
    // It does not download an IPSW, install the OS or start a Mac.
    private func verifyMacStorage(on mount: String, directory: URL, model: String) async throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: model))
        let hardwareModel = try #require(VZMacHardwareModel(dataRepresentation: data))
        var machine = sample(firstBoot: true)
        machine.instanceID = UUID()
        let host = try Host([machine])
        let hardware = Hardware(folder: host.root.appendingPathComponent("machines/dev"))
        try FileManager.default.removeItem(at: hardware.disk)
        try FileManager.default.removeItem(at: hardware.auxiliary)
        try hardware.initializeMac(hardwareModel, size: machine.disk)
        let id = try Data(contentsOf: hardware.identifier)
        try await host.call(Request(command: .snapshotCreate, name: "dev", source: "baseline"))
        try await host.call(Request(command: .storageMove, name: "dev", force: true, storageMount: mount))
        try await host.call(Request(command: .storageDetach, name: "dev", force: true))
        let replacement = try Host([])
        try await replacement.call(Request(command: .storageAttach, name: "dev", storageMount: mount))
        try await replacement.call(Request(command: .snapshotRestore, name: "dev", source: "baseline", force: true))
        let restored = Hardware(folder: directory.appendingPathComponent("machine"))
        #expect(try Data(contentsOf: restored.identifier) == id)
        #expect(try await replacement.status().machine.instanceID == machine.instanceID)
        try await replacement.call(Request(command: .rm, name: "dev", force: true))
    }

    @Test func maintenanceBlocksStartsAndReportsPausedGuests() async throws {
        let h = try Host()
        let gate = h.root.appendingPathComponent("maintenance")
        let manager = try Manager(root: h.root, makeGuest: { _, _ in PreparedGuest(Runtime()) {} },
                                  routes: { [] }, maintenance: { FileManager.default.fileExists(atPath: gate.path) })
        try Data().write(to: gate)
        let ready = try await manager.handle(Request(command: .info), image: nil)
        #expect(ready.message.hasSuffix("Maintenance      ready"))
        #expect(ready.upgradeBlockers?.first?.contains("maintenance") == true)
        await #expect(throws: Failure.self) {
            try await manager.handle(Request(command: .run, name: "dev"), image: nil)
        }
        try FileManager.default.removeItem(at: gate)
        _ = try await manager.handle(Request(command: .run, name: "dev"), image: nil)
        _ = try await manager.handle(Request(command: .pause, name: "dev"), image: nil)
        let preview = try await manager.handle(Request(command: .info), image: nil)
        #expect(preview.upgradeBlockers == ["Resume and shut down dev (paused)."])
        #expect(!preview.message.contains("Maintenance"))
        try Data().write(to: gate)
        let busy = try await manager.handle(Request(command: .info), image: nil)
        #expect(busy.message.hasSuffix("Maintenance      busy"))
    }

    @Test func cliToDaemonRoundTrip() async throws {
        let h = try Host([sample(firstBoot: true)])
        let destination = h.listener.endpoint
        let lines: [String] = try await withCheckedThrowingContinuation { result in
            DispatchQueue.global().async {
                result.resume(with: Result {
                    var cli = testCLI()
                    var lines = [String]()
                    cli.output = { lines.append($0) }
                    cli.transport = { request, image, _ in
                        let connection = NSXPCConnection(listenerEndpoint: destination)
                        return try exchange(request, image: image, over: connection, timeout: .now() + 10)
                    }
                    try cli.run(["template", "create", "gold", "--from", "dev"])
                    try cli.run(["create", "ci", "--from", "gold", "--user", "worker", "--full-name", "CI Worker"])
                    try cli.run(["inspect", "ci"])
                    try cli.run(["rm", "ci", "--yes"])
                    try cli.run(["template", "rm", "gold", "--yes"])
                    return lines
                })
            }
        }
        #expect(lines.count == 5)
        let json = try #require(lines.first(where: { $0.hasPrefix("{") }))
        let status = try JSONDecoder().decode(Status.self, from: Data(json.utf8))
        #expect(status.machine.user == "worker")
        #expect(status.machine.account?.fullName == "CI Worker")
        #expect(status.machine.firstBoot)
        #expect(try await h.call(Request(command: .ps)).machines.map(\.machine.name) == ["dev"])
    }

    @Test func infoImageAndDiscovery() async throws {
        let h = try Host([sample("zulu"), sample("alpha")])
        let info = try await h.call(Request(command: .info))
        #expect(info.message.contains("spookd \(spookVersion) online"))
        #expect(info.serviceVersion == spookVersion)
        #expect(info.canShareOperatorDirectory == true)
        #expect(info.message.contains(h.root.path))
        #expect(info.upgradeBlockers == [])
        #expect(!info.message.contains("Maintenance"))
        let image = try await h.call(Request(command: .image))
        #expect(image.message == "fixture.ipsw")
        let list = try await h.call(Request(command: .ps))
        #expect(list.machines.map(\.machine.name) == ["alpha", "zulu"])
        #expect(try await h.status("alpha").state == "stopped")
    }

    @Test func respectsRuntimeCapabilities() async throws {
        let host = try Host()
        try await host.call(Request(command: .run, name: "dev"))
        await #expect(throws: Failure.self) { try await host.call(Request(command: .resume, name: "dev")) }
        try await host.call(Request(command: .pause, name: "dev"))
        await #expect(throws: Failure.self) { try await host.call(Request(command: .pause, name: "dev")) }
        #expect(try await host.status().state == "paused")
    }

    @Test func rejectsInvalidResourcesBeforeImageFetch() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = try Manager(root: root, fetchImage: { _ in
            Issue.record("Invalid resources must fail before fetching an IPSW.")
            throw Failure("Unexpected image request.")
        }, routes: { [] })
        let limits = VZVirtualMachineConfiguration.self
        var request = Request(command: .create, name: "dev")
        request.cpus = limits.maximumAllowedCPUCount + 1
        let cpuError = try await #require(throws: Failure.self) { try await manager.handle(request, image: nil) }
        #expect(cpuError.localizedDescription.contains("virtual CPUs"))
        request.cpus = nil
        let mib = UInt64(1 << 20)
        for bytes in [limits.minimumAllowedMemorySize - mib, 4 * gib + 1, limits.maximumAllowedMemorySize + mib] {
            request.memory = bytes
            let error = try await #require(throws: Failure.self) { try await manager.handle(request, image: nil) }
            #expect(error.localizedDescription.contains("whole number of MiB"))
        }
        #expect(try await manager.handle(Request(command: .ps), image: nil).machines.isEmpty)
    }

    @Test func networkFailureDoesNotChangeSubnetOrPublishClone() async throws {
        let host = try Host()
        try await host.call(Request(command: .templateCreate, name: "dev", source: "base"))
        var attempts = [String]()
        let manager = try Manager(root: host.root, makeGuest: { _, machine in
            attempts.append(try #require(machine.subnet))
            throw Failure("Network reservation failed.")
        }, routes: { [] })
        await #expect(throws: Failure.self) {
            try await manager.handle(Request(command: .create, name: "job", source: "base"), image: nil)
        }
        #expect(attempts == ["192.168.65"])
        #expect(try await manager.handle(Request(command: .ps), image: nil).machines.map(\.machine.name) == ["dev"])
        #expect(!FileManager.default.fileExists(atPath: host.root.appendingPathComponent("machines/job").path))
    }

    @Test(.tags(.concurrency), .timeLimit(.minutes(1))) func bootReservesNameAndDiskUntilFailure() async throws {
        let h = try Host([sample(), sample("other")])
        try await h.call(Request(command: .volumeCreate, name: "work", disk: gib))
        let run = Request(command: .run, name: "dev", volumes: ["work"])
        let other = Request(command: .run, name: "other", volumes: ["work"])
        h.runtime.failBoot = true
        try await confirmation("Inspect reservations while boot is in progress") { entered in
            h.runtime.duringBoot = { [unowned h] _ in
                entered()
                let status = try await h.status()
                #expect(status.state == "starting" && status.startedAt == nil)
                #expect(try await h.call(Request(command: .volumeList)).disks?.first?.machine == "dev")
                await #expect(throws: Failure.self) { try await h.call(Request(command: .rm, name: "dev", force: true)) }
                await #expect(throws: Failure.self) { try await h.call(other) }
            }
            defer { h.runtime.duringBoot = nil }
            let failure = try await #require(throws: Failure.self) { try await h.call(run) }
            #expect(failure.localizedDescription.contains("Boot failure"))
        }
        #expect(try await h.status().state == "stopped")
        try await h.call(other)
        #expect(try await h.call(Request(command: .volumeList)).disks?.first?.machine == "other")
    }

    @Test(.tags(.concurrency), .timeLimit(.minutes(1))) func stopCallbackDuringBootCannotPublishSuccess() async throws {
        let h = try Host([sample(firstBoot: true)])
        h.runtime.duringBoot = { [unowned h] runtime in h.manager.guestStopped(runtime) }
        let run = Request(command: .run, name: "dev", password: UUID().uuidString)
        await #expect(throws: Failure.self) { try await h.call(run) }
        let status = try await h.status()
        #expect(status.state == "stopped" && status.startedAt == nil && status.machine.firstBoot)
        h.runtime.duringBoot = nil
        try await h.call(run)
        #expect(try await h.status().startedAt != nil)
    }

    @Test(.tags(.concurrency), .timeLimit(.minutes(1))) func forcedStopAndDelegateCleanUpOnlyOnce() async throws {
        var guest = sample()
        guest.ephemeral = true
        let h = try Host([guest])
        try await h.call(Request(command: .run, name: "dev"))
        try await confirmation("Stop delegate fires during forced stop") { stopped in
            h.runtime.duringStop = { [unowned h] runtime in
                stopped()
                h.manager.guestStopped(runtime)
            }
            defer { h.runtime.duringStop = nil }
            try await h.call(Request(command: .stop, name: "dev", force: true))
        }
        h.manager.guestStopped(h.runtime)
        #expect(try await h.call(Request(command: .ps)).machines.isEmpty)
        let events = try await h.call(Request(command: .events)).events ?? []
        #expect(events.filter { $0.action == "runtime" && $0.outcome == "stopped" }.count == 1)
    }

    @Test func lifecycle() async throws {
        let h = try Host()
        try await h.call(Request(command: .run, name: "dev"))
        #expect(try await h.status().state == "running")
        for action: Request.Command in [.run, .rm, .snapshotCreate, .templateCreate] {
            await #expect(throws: Failure.self) {
                try await h.call(Request(command: action, name: "dev", source: "label", force: true))
            }
        }
        try await h.call(Request(command: .pause, name: "dev"))
        #expect(try await h.status().state == "paused")
        try await h.call(Request(command: .resume, name: "dev"))
        #expect(try await h.status().state == "running")
        try await h.call(Request(command: .stop, name: "dev"))
        #expect(h.runtime.stopRequested)
        #expect(try await h.status().state == "running")
        try await h.call(Request(command: .stop, name: "dev", force: true))
        #expect(try await h.status().state == "stopped")
        try await h.call(Request(command: .rm, name: "dev", force: true))
        #expect(try await h.call(Request(command: .ps)).machines.isEmpty)
    }

    @Test func suspendPreflightRejectsBeforePausing() async throws {
        let host = try Host(validateSave: { throw Failure("Unsupported device") })
        #expect(try await host.status().saveRestoreConfigurationSupported == nil)
        try await host.call(Request(command: .run, name: "dev"))
        #expect(try await host.status().saveRestoreConfigurationSupported == false)
        let failure = try await #require(throws: Failure.self) {
            try await host.call(Request(command: .suspend, name: "dev"))
        }
        #expect(failure.localizedDescription.contains("Unsupported device"))
        #expect(host.runtime.pauseCount == 0)
        #expect(host.runtime.state == .running)
        #expect(try await host.status().machine.savedState == nil)
        try await host.call(Request(command: .pause, name: "dev"))
        #expect(host.runtime.state == .paused)
    }

    @Test func suspendPauseFailureNeverStartsSave() async throws {
        let host = try Host()
        try await host.call(Request(command: .run, name: "dev"))
        host.runtime.failPause = true
        await #expect(throws: Failure.self) { try await host.call(Request(command: .suspend, name: "dev")) }
        #expect(try await host.status().state == "running")
        let events = try await host.call(Request(command: .events)).events ?? []
        #expect(events.filter { $0.action == "suspend" }.map(\.outcome) == ["requested", "pausing", "failed"])
    }

    @Test(arguments: [true, false])
    func suspendLosingRuntimeDiscardsPartialSave(delegateFirst: Bool) async throws {
        let host = try Host()
        try await host.call(Request(command: .run, name: "dev"))
        #expect(try await host.status().saveRestoreConfigurationSupported == true)
        host.runtime.crashOnSave = true
        if delegateFirst {
            host.runtime.notifyOnCrash = { [weak manager = host.manager] vm, error in
                manager?.runtimeFailed(vm, error: error)
            }
        }
        let failure = try await #require(throws: Failure.self) {
            try await host.call(Request(command: .suspend, name: "dev"))
        }
        #expect(failure.localizedDescription.contains("No saved state"))
        #expect(host.runtime.state == .error)
        #expect(try await host.status().state == "stopped")
        if !delegateFirst { host.manager.runtimeFailed(host.runtime, error: Failure("Late callback")) }
        let events = try await host.call(Request(command: .events)).events ?? []
        #expect(events.filter { $0.action == "runtime" && $0.outcome == "failed" }.count == 1)
        #expect(events.filter { $0.action == "suspend" }.map(\.outcome) == ["requested", "pausing", "saving", "failed"])
        #expect(try await host.status().machine.savedState == nil)
        let files = try FileManager.default.contentsOfDirectory(atPath: host.root.appendingPathComponent("machines/dev").path)
        #expect(!files.contains { $0.hasSuffix(".vzvmsave") })
    }

    @Test(arguments: [Request.Command.resume, .discardState])
    func savedStateIsSingleUse(_ action: Request.Command) async throws {
        let h = try Host()
        try await h.call(Request(command: .run, name: "dev"))
        h.runtime.failSave = true
        await #expect(throws: Failure.self) { try await h.call(Request(command: .suspend, name: "dev")) }
        #expect(h.runtime.state == .running)
        h.runtime.failSave = false
        h.runtime.failStop = true
        await #expect(throws: Failure.self) { try await h.call(Request(command: .suspend, name: "dev")) }
        #expect(h.runtime.state == .running)
        #expect(try await h.status().machine.savedState == nil)
        h.runtime.failStop = false
        try await h.call(Request(command: .suspend, name: "dev"))
        #expect(try await h.status().state == "suspended")
        let id = try #require(try await h.status().machine.savedState)
        let file = h.root.appendingPathComponent("machines/dev/\(id).vzvmsave")
        #expect(FileManager.default.fileExists(atPath: file.path))
        for command: Request.Command in [.run, .rm, .networkSet, .storageMove, .templateCreate] {
            await #expect(throws: Failure.self) { try await h.call(Request(command: command, name: "dev", force: true)) }
        }
        try await h.call(Request(command: action, name: "dev"))
        let events = try await h.call(Request(command: .events)).events ?? []
        let stages = events.filter { $0.action == "suspend" }.map(\.outcome)
        #expect(Array(stages.suffix(6)) == ["requested", "pausing", "saving", "committing", "stopping", "completed"])
        let restore = events.filter { $0.action == "resume" }.map(\.outcome)
        #expect(restore == (action == .resume ? ["requested", "restoring", "resuming", "completed"] : []))
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(try await h.status().state == (action == .resume ? "running" : "stopped"))
        #expect(try await h.status().machine.savedState == nil)
    }

    @Test func corruptSavedStateRequiresExplicitDiscard() async throws {
        let h = try Host()
        try await h.call(Request(command: .run, name: "dev"))
        try await h.call(Request(command: .suspend, name: "dev"))
        let suspended = try await h.status()
        #expect(!suspended.isActive)
        let id = try #require(suspended.machine.savedState)
        let file = h.root.appendingPathComponent("machines/dev/\(id).vzvmsave")
        try Data().write(to: file)
        await #expect(throws: Failure.self) { try await h.call(Request(command: .resume, name: "dev")) }
        #expect(try await h.status().machine.savedState == id)
        #expect(h.runtime.state == .stopped)
        try await h.call(Request(command: .discardState, name: "dev"))
        try await h.call(Request(command: .run, name: "dev"))
        #expect(try await h.status().isActive)
    }

    @Test func nativeShutdownWaitsForGuest() async throws {
        let h = try Host()
        try await h.call(Request(command: .run, name: "dev"))
        try await h.call(Request(command: .pause, name: "dev"))
        await #expect(throws: Failure.self) { try await h.call(Request(command: .stop, name: "dev")) }
        #expect(!h.runtime.stopRequested)
        #expect(h.runtime.state == .paused)
        try await h.call(Request(command: .resume, name: "dev"))
        let reply = try await h.call(Request(command: .stop, name: "dev"))
        #expect(reply.message.contains("confirmation"))
        #expect(h.runtime.stopRequested)
        #expect(try await h.status().state == "running")
        let pending = try await h.call(Request(command: .events)).events?.last
        #expect(pending?.action == "stop")
        #expect(pending?.outcome == "submitted")
        h.runtime.state = .stopped
        #expect(try await h.status().state == "stopping")
        h.manager.guestStopped(h.runtime)
        #expect(try await h.status().state == "stopped")
        let final = try await h.call(Request(command: .events)).events?.last
        #expect(final?.action == "runtime")
        #expect(final?.outcome == "stopped")
    }

    @Test func provisioningAndFailureRecovery() async throws {
        var vm = sample(firstBoot: true)
        vm.account = Account(fullName: "CI Builder", remoteLogin: false, autoLogin: true)
        let h = try Host([vm])
        let first = Request(command: .run, name: "dev", password: "fixture-secret")
        await #expect(throws: Failure.self) { try await h.call(Request(command: .run, name: "dev")) }
        h.runtime.failBoot = true
        await #expect(throws: Failure.self) { try await h.call(first) }
        #expect(try await h.status().machine.firstBoot)
        h.runtime.failBoot = false
        try await h.call(first)
        let setup = try #require(h.runtime.setup)
        #expect(setup.username == "builder")
        #expect(setup.fullName == "CI Builder")
        #expect(setup.password == first.password)
        #expect(!setup.enablesRemoteLogin && setup.logsInAutomatically)
        let status = try await h.status()
        #expect(!status.machine.firstBoot)
        let contents = try String(contentsOf: h.root.appendingPathComponent("machines/dev/config.json"), encoding: .utf8)
        #expect(!contents.contains("fixture-secret"))
        try await h.call(Request(command: .stop, name: "dev", force: true))
        try await h.call(Request(command: .run, name: "dev"))
        #expect(h.runtime.setup == nil)
    }

    @Test(.tags(.storage)) func snapshotsAndTemplates() async throws {
        let h = try Host([sample(firstBoot: true)])
        let aux = h.root.appendingPathComponent("machines/dev/auxiliary.img")
        try await h.call(Request(command: .snapshotCreate, name: "dev", source: "before"))
        try Data("changed".utf8).write(to: aux)
        let snapshots = try await h.call(Request(command: .snapshotList, name: "dev"))
        #expect(snapshots.message.contains("before"))
        await #expect(throws: Failure.self) {
            try await h.call(Request(command: .snapshotRestore, name: "dev", source: "before"))
        }
        #expect(try Data(contentsOf: aux) == Data("changed".utf8))
        try await h.call(Request(command: .snapshotRestore, name: "dev", source: "before", force: true))
        #expect(try Data(contentsOf: aux) == Data("original".utf8))
        try await h.call(Request(command: .snapshotRemove, name: "dev", source: "before", force: true))
        #expect(try await h.call(Request(command: .snapshotList, name: "dev")).message.isEmpty)
        try await h.call(Request(command: .templateCreate, name: "dev", source: "gold"))
        #expect(try await h.call(Request(command: .templateList)).message.contains("gold\tmacos\tunprovisioned"))
        try await h.call(Request(command: .create, name: "one", source: "gold", ephemeral: true))
        try await h.call(Request(command: .create, name: "two", source: "gold"))
        try await h.call(Request(command: .templateRemove, name: "gold", force: true))
        let one = try await h.status("one").machine
        let two = try await h.status("two").machine
        #expect(one.layers == 1 && two.layers == 1)
        #expect(one.mac != two.mac && one.ip != two.ip && one.instanceID != two.instanceID)
        let dir = h.root.appendingPathComponent("machines/one")
        let other = h.root.appendingPathComponent("machines/two")
        #expect(try Data(contentsOf: Hardware(folder: dir).identifier) != Data(contentsOf: Hardware(folder: other).identifier))
        #expect(try !Disks.attachment(dir, count: 1).isReadOnly)
        try await h.call(Request(command: .run, name: "one", password: "temporary"))
        try await h.call(Request(command: .stop, name: "one", force: true))
        #expect(!FileManager.default.fileExists(atPath: dir.path))
        let reloaded = try Manager(root: h.root)
        let list = try await reloaded.handle(Request(command: .ps), image: nil)
        #expect(list.machines.map(\.machine.name) == ["dev", "two"])
    }

    @Test(.tags(.storage)) func snapshotRestoresFirstBootWithoutChangingIdentity() async throws {
        var machine = sample(firstBoot: true)
        machine.instanceID = UUID()
        let host = try Host([machine])
        let before = try await host.status().machine
        try await host.call(Request(command: .snapshotCreate, name: "dev", source: "clean"))
        try await host.call(Request(command: .run, name: "dev", password: UUID().uuidString))
        #expect(try await host.status().machine.firstBoot == false)
        let restore = Request(command: .snapshotRestore, name: "dev", source: "clean", force: true)
        await #expect(throws: Failure.self) { try await host.call(restore) }
        try await host.call(Request(command: .stop, name: "dev", force: true))
        try await host.call(restore)
        let restored = try await host.status().machine
        #expect(restored.firstBoot)
        #expect(restored.instanceID == machine.instanceID)
        #expect(restored.instanceID == before.instanceID)
        #expect(restored.ip == before.ip)
        await #expect(throws: Failure.self) { try await host.call(Request(command: .run, name: "dev")) }
    }

    @Test("Missing storage names suggest the appropriate list command", arguments: [
        (Request.Command.create, "template"), (.templateRemove, "template"),
        (.snapshotRestore, "snapshot"), (.snapshotRemove, "snapshot")
    ])
    func missingStorageNamesHaveRecoveryCommands(command: Request.Command, kind: String) async throws {
        let host = try Host()
        let request = switch command {
        case .create: Request(command: command, name: "new", source: "missing")
        case .templateRemove: Request(command: command, name: "missing", force: true)
        default: Request(command: command, name: "dev", source: "missing", force: true)
        }
        let error = try await #require(throws: Failure.self) { try await host.call(request) }
        #expect(error.localizedDescription.contains("Unknown \(kind) 'missing'"))
        #expect(error.localizedDescription.contains("spook \(kind) list"))
    }

    @Test func preparedCloneInheritsLoginAndRejectsAccountChanges() async throws {
        var base = sample()
        base.instanceID = UUID()
        let host = try Host([base])
        try await host.call(Request(command: .templateCreate, name: "dev", source: "prepared"))
        var request = Request(command: .create, name: "job", source: "prepared")
        request.account = Account(fullName: "Other", remoteLogin: true, autoLogin: false)
        await #expect(throws: Failure.self) { try await host.call(request) }
        request.account = nil
        try await host.call(request)
        let original = try await host.status().machine
        let clone = try await host.status("job").machine
        #expect(!clone.firstBoot)
        #expect(clone.user == original.user)
        #expect(clone.instanceID != original.instanceID)
        #expect(clone.ip != original.ip)
    }

    @Test func fileHandleAcrossXPC() async throws {
        let h = try Host([])
        let url = try temporaryFile(String(repeating: "a", count: 4096))
        defer { try? FileManager.default.removeItem(at: url) }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        try await h.call(Request(command: .create, name: "imported", guest: .linux), image: file)
        let imported = try await h.status("imported")
        #expect(imported.machine.disk == 4096)
        let limit = VZVirtualMachineConfiguration.maximumAllowedMemorySize
        #expect(imported.machine.memory == min(8 * gib, limit - limit % gib))
        #expect(!imported.machine.firstBoot)
        #expect(try Data(contentsOf: h.root.appendingPathComponent("machines/imported/disk.img")) == Data(contentsOf: url))
    }

    @Test func capacity() async throws {
        let h = try Host([sample("one"), sample("two"), sample("three")])
        try await h.call(Request(command: .run, name: "one"))
        try await h.call(Request(command: .run, name: "two"))
        try await h.call(Request(command: .pause, name: "two"))
        let disk = try temporaryFile(String(repeating: "a", count: 4096))
        defer { try? FileManager.default.removeItem(at: disk) }
        for name in ["linux1", "linux2", "linux3"] {
            let image = try FileHandle(forReadingFrom: disk)
            defer { try? image.close() }
            try await h.call(Request(command: .create, name: name, guest: .linux), image: image)
            try await h.call(Request(command: .run, name: name))
            #expect(try await h.status(name).state == "running")
        }
        let limit = try await #require(throws: Failure.self) { try await h.call(Request(command: .run, name: "three")) }
        #expect(limit.localizedDescription.contains("Two macOS guests"))
        #expect(try await h.status("three").state == "stopped")
        try await h.call(Request(command: .stop, name: "two", force: true))
        try await h.call(Request(command: .run, name: "three"))
    }

    @Test(arguments: [Request.Command.pause, .resume, .stop])
    func rejectsOperationsOnStoppedGuest(_ command: Request.Command) async throws {
        let h = try Host()
        let failure = try await #require(throws: Failure.self) {
            try await h.call(Request(command: command, name: "dev"))
        }
        #expect(failure.localizedDescription.contains("dev is stopped"))
        #expect(try await h.status().state == "stopped")
    }

    @Test(.tags(.storage))
    func removingStoppedGuestRequiresConfirmation() async throws {
        let h = try Host()
        let failure = try await #require(throws: Failure.self) {
            try await h.call(Request(command: .rm, name: "dev"))
        }
        #expect(failure.localizedDescription.contains("confirm removal"))
        #expect(try await h.status().state == "stopped")
    }

    @Test(.tags(.storage), arguments: [Request.Command.snapshotRemove, .templateRemove])
    func removingExistingCopyRequiresConfirmation(_ command: Request.Command) async throws {
        let h = try Host()
        let snapshot = command == .snapshotRemove
        let create = Request(command: snapshot ? .snapshotCreate : .templateCreate, name: "dev", source: "gold")
        let list = snapshot ? Request(command: .snapshotList, name: "dev") : Request(command: .templateList)
        var remove = snapshot ? Request(command: command, name: "dev", source: "gold") : Request(command: command, name: "gold")
        try await h.call(create)
        let before = try await h.call(list).message
        try #require(before.contains("gold"))
        let failure = try await #require(throws: Failure.self) { try await h.call(remove) }
        #expect(failure.localizedDescription.contains("Confirm with --yes"))
        #expect(try await h.call(list).message == before)
        remove.force = true
        try await h.call(remove)
        #expect(try await h.call(list).message.isEmpty)
        #expect(try await h.status().state == "stopped")
    }

    @Test(.tags(.concurrency), .timeLimit(.minutes(1))) func malformedRequestRepliesOnce() async throws {
        let h = try Host()
        try await confirmation("Decode failure returned to client") { replied in
            let reply = AsyncReply()
            h.endpoint.service.perform(Data("{}".utf8), image: nil) { bytes in
                replied()
                reply.finish(.success(bytes))
            }
            let bytes = try await reply.receive(until: .now + .seconds(5)) { @Sendable in }
            let response = try JSONDecoder().decode(Response.self, from: bytes)
            #expect(response.error != nil)
        }
    }

    @Test func listenerRefusesWrongOwner() throws {
        let h = try Host()
        let other = Service(manager: h.endpoint.service.manager, owner: geteuid() &+ 1)
        let connection = NSXPCConnection(listenerEndpoint: h.listener.endpoint)
        defer { connection.invalidate() }
        #expect(!other.listener(h.listener, shouldAcceptNewConnection: connection))
    }
}

extension DaemonTests {
    @Test("Incompatible requests cannot remove a VM", arguments: incompatibleProtocolVersions)
    func incompatibleRemoval(version: Int?) async throws {
        let host = try Host()
        let folder = host.root.appendingPathComponent("machines/dev")
        let config = folder.appendingPathComponent("config.json")
        let disk = folder.appendingPathComponent("disk.img")
        let original = try Data(contentsOf: config)
        let error = try await #require(throws: Failure.self) {
            try await host.call(Request(command: .rm, name: "dev", force: true, protocolVersion: version))
        }
        #expect(error.localizedDescription.contains("Unsupported XPC protocol version"))
        #expect(try await host.status().state == "stopped")
        #expect(try Data(contentsOf: config) == original)
        #expect(FileManager.default.fileExists(atPath: disk.path))
    }

    @Test func bootJournalOmitsPassword() async throws {
        let host = try Host([sample(firstBoot: true)])
        try await host.call(Request(command: .run, name: "dev", password: "test-private-value"))
        let row = try await host.status()
        #expect(row.startedAt != nil)
        let events = try await host.call(Request(command:.events)).events
        #expect(events?.last?.outcome == "completed")
        #expect(events?.last?.machine == "dev")
        let journal = try String(contentsOf: host.root.appendingPathComponent("events.json"), encoding: .utf8)
        #expect(!journal.contains("test-private-value"))
        let progress = try await host.call(Request(command:.progress, operation:UUID()))
        #expect(progress.progress == nil)
        try await host.call(Request(command:.stop, name:"dev", force:true))
    }

    @Test(.tags(.storage)) func reopenPrivateLibraryAndRejectVolumeChanges() async throws {
        let host = try Host([])
        let directory = host.root.resolvingSymlinksInPath().appendingPathComponent("private", isDirectory: true)
        let marker = host.root.appendingPathComponent("storage.json")
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let location = try LibraryLocation.validated(directory)
        try JSONEncoder().encode(location).write(to: marker)
        let reopened = try Manager(root: host.root)
        let info = try await reopened.handle(Request(command: .info), image: nil)
        #expect(info.storagePath == directory.path)
        let link = host.root.appendingPathComponent("link")
        try fm.createSymbolicLink(at: link, withDestinationURL: directory)
        #expect(throws: Failure.self) { try LibraryLocation.validated(link) }
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
        await #expect(throws: Failure.self) { try await reopened.handle(Request(command: .ps), image: nil) }
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        let changed = LibraryLocation(url: directory, volume: UUID().uuidString)
        try JSONEncoder().encode(changed).write(to: marker)
        #expect(throws: Failure.self) { try Manager(root: host.root) }
        try JSONEncoder().encode(location).write(to: marker)
        _ = try await reopened.handle(Request(command: .storage), image: nil)
        #expect(!fm.fileExists(atPath: marker.path))
        let defaults = try await reopened.handle(Request(command: .info), image: nil)
        #expect(defaults.storagePath == host.root.path)
    }

    @Test(.tags(.storage)) func storageSafety() async throws {
        let host = try Host()
        let fm = FileManager.default
        let dir = host.root.appendingPathComponent("images")
        let other = dir.appendingPathComponent("unrelated.ipsw")
        for name in ["macOS-10.ipsw","macOS-9.ipsw","unrelated.ipsw"] {
            try Data([1,2,3]).write(to:dir.appendingPathComponent(name))
        }
        try fm.createSymbolicLink(at:dir.appendingPathComponent("macOS-8.ipsw"),withDestinationURL:other)
        let items = try await host.call(Request(command:.images)).files
        #expect(items?.map(\.name) == ["macOS-10.ipsw","macOS-9.ipsw"])
        let usage = try await host.call(Request(command:.diskUsage))
        #expect(usage.files?.count == 5 && usage.volumeFree != nil)
        #expect(usage.files?.first?.logicalBytes ?? 0 >= 1024*1024)
        await #expect(throws: Failure.self) { try await host.call(Request(command:.imageRemove, name:"../config.json", force:true)) }
        await #expect(throws: Failure.self) { try await host.call(Request(command:.storage, source:"/tmp")) }
        let preview = try await host.call(Request(command:.prune,force:true,dryRun:true))
        #expect(preview.files?.map(\.name) == ["macOS-9.ipsw"])
        #expect(fm.fileExists(atPath: dir.appendingPathComponent("macOS-9.ipsw").path))
        try await host.call(Request(command:.prune,force:true))
        #expect(!fm.fileExists(atPath: dir.appendingPathComponent("macOS-9.ipsw").path))
        let name = "macOS-10.ipsw"
        await #expect(throws: Failure.self) { try await host.call(Request(command: .imageRemove, name: name)) }
        #expect(fm.fileExists(atPath: dir.appendingPathComponent(name).path))
        try await host.call(Request(command: .imageRemove, name: name, force: true))
        #expect(try await host.call(Request(command: .images)).files?.isEmpty == true)
        #expect(fm.fileExists(atPath: other.path))
        #expect(try await host.call(Request(command:.ps)).machines.count == 1)
    }
}

extension DaemonTests {
    @Test(.tags(.storage)) func dataDiskLifecycle() async throws {
        let h = try Host([sample(), sample("other")])
        let create = Request(command: .volumeCreate, name: "work", disk: gib)
        try await h.call(create)
        await #expect(throws: Failure.self) { try await h.call(create) }
        let rows = try await h.call(Request(command: .volumeList))
        let row = try #require(rows.disks?.first)
        #expect(row.format == "asif" && row.capacity == 1 << 30 && row.allocated < gib)
        let boot = Request(command: .run, name: "dev", volumes: ["work"])
        let remove = Request(command: .volumeRemove, name: "work", force: true)
        try await h.call(boot)
        let busy = try await h.call(Request(command: .volumeList))
        #expect(busy.disks?.first?.machine == "dev")
        await #expect(throws: Failure.self) { try await h.call(remove) }
        await #expect(throws: Failure.self) { try await h.call(Request(command: .run, name: "other", volumes: ["work"])) }
        try await h.call(Request(command: .stop, name: "dev", force: true))
        try await h.call(Request(command: .rm, name: "dev", force: true))
        #expect(try await h.call(Request(command: .volumeList)).disks?.count == 1)
        try await h.call(remove)
        #expect(try await h.call(Request(command: .volumeList)).disks?.isEmpty == true)
    }

    @Test(.tags(.storage)) func attachmentSafety() async throws {
        let h = try Host()
        let contents = try await h.call(Request(command: .diskInspect, name: "dev"))
        #expect(contents.disks?.first?.format == "raw")
        for path in ["/", h.root.path, h.root.appendingPathComponent("machines").path] {
            await #expect(throws: Failure.self) { try await h.call(Request(command: .run, name: "dev", share: path)) }
        }
        let install = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: install, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: install) }
        try await h.call(Request(command: .run, name: "dev", share: install.resolvingSymlinksInPath().path))
        await #expect(throws: Failure.self) { try await h.call(Request(command: .diskInspect, name: "dev")) }
    }

    @Test(.tags(.storage)) func independentASIFChains() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let disk = root.appendingPathComponent("disk.img")
        try Disks.create(disk, size: gib)
        _ = try Disks.attachment(root, count: 0)
        try Disks.branch(root, count: 0)
        try Disks.branch(root, count: 1)
        let layers = try Disks.inspect(root, count: 2)
        try #require(layers.count == 3)
        let ids = try layers.map { try #require($0.uuid) }
        #expect(Set(ids).count == 3)
        #expect(layers[0].uuid == layers[1].parent)
        #expect(layers[1].uuid == layers[2].parent)
        _ = try Disks.attachment(root, count: 2)
        try FileManager.default.moveItem(at: disk, to: root.appendingPathComponent("backup"))
        try Disks.create(disk, size: gib)
        // The replacement is valid on its own, but cannot parent the existing overlays.
        let replacement = try Disks.inspect(root, count: 0)
        #expect(replacement.first?.uuid != layers[0].uuid)
        #expect(throws: (any Error).self) { try Disks.inspect(root, count: 2) }
        try FileManager.default.moveItem(at: disk, to: root.appendingPathComponent("replacement"))
        try FileManager.default.moveItem(at: root.appendingPathComponent("backup"), to: disk)
        let recovered = try Disks.inspect(root, count: 2)
        #expect(recovered.map(\.uuid) == layers.map(\.uuid))
    }
}

private final class TrialWriter: NSObject, UserDataWriter, Sendable {
    let deny: Bool
    init(deny: Bool) { self.deny = deny }
    func stage(_ path: String, device: Int32, user: String, reply: @escaping @Sendable (String?) -> Void) {
        #expect(path == "mock-mount" && device == 42 && user == "builder")
        reply(deny ? "Authorization denied" : nil)
    }
}

extension DaemonTests {
    @Test(arguments: [false, true])
    func userDataRoundTrip(denied: Bool) async throws {
        let host = try Host([sample(firstBoot: true)])
        try await host.call(Request(command: .templateCreate, name: "dev", source: "gold"))
        host.manager.prepareUserData = { folder, layers, user in
            #expect(layers == 1 && folder.lastPathComponent.hasPrefix(".branch-"))
            let caller = try #require(GuestPreparation.caller)
            try await StorageIO.write {
                try caller.write(path: "mock-mount", device: 42, user: user)
            }
        }
        func stage(deny: Bool) async throws {
            let connection = NSXPCConnection(listenerEndpoint: host.listener.endpoint)
            connection.exportedInterface = NSXPCInterface(with: UserDataWriter.self)
            connection.exportedObject = TrialWriter(deny: deny)
            let request = Request(command: .createUserData, name: "child", source: "gold")
            _ = try await exchangeAsync(request, image: nil, over: connection, deadline: .now + .seconds(10))
        }
        if denied {
            let failure = try await #require(throws: Failure.self) { try await stage(deny: true) }
            #expect(failure.localizedDescription == "Authorization denied")
            #expect(!FileManager.default.fileExists(atPath: host.root.appendingPathComponent("machines/child").path))
        }
        // A retry must be able to reserve both the same name and the installation slot.
        try await stage(deny: false)
        #expect(try await host.status("child").machine.firstBoot)
        let files = try FileManager.default.contentsOfDirectory(atPath: host.root.appendingPathComponent("machines").path)
        #expect(!files.contains { $0.hasPrefix(".branch-") })
        try await host.call(Request(command: .templateRemove, name: "gold", force: true))
    }

    @Test func offlineKeysStayWithOneGuest() async throws {
        let host = try Host([sample(firstBoot: true)])
        try await host.call(Request(command: .templateCreate, name: "dev", source: "gold"))
        host.manager.prepareUserData = { _, layers, user in
            #expect(layers == 1 && user == "worker")
        }
        var request = Request(command: .create, name: "keyed", source: "gold")
        request.user = "worker"
        request.account = Account(remoteLogin: true, autoLogin: false, offlineKeys: true)
        await #expect(throws: Failure.self) { try await host.call(request) }
        request.command = .createOfflineKeys
        try await host.call(request)
        let child = try await host.status("keyed").machine
        #expect(child.account?.offlineKeys == true)
        await #expect(throws: Failure.self) {
            try await host.call(Request(command: .templateCreate, name: "keyed", source: "leak"))
        }
        try await host.call(Request(command: .create, name: "sibling", source: "gold"))
        let sibling = try await host.status("sibling").machine
        #expect(sibling.account?.offlineKeys != true)
    }

    @Test func userDataRejectsPreparedTemplate() async throws {
        let host = try Host()
        try await host.call(Request(command: .templateCreate, name: "dev", source: "prepared"))
        await #expect(throws: Failure.self) {
            try await host.call(Request(command: .createUserData, name: "child", source: "prepared"))
        }
    }
}

extension DaemonTests {
    @Test func userDataRetainsAttachedDiskWithoutPublishing() async throws {
        let host = try Host([sample(firstBoot: true)])
        try await host.call(Request(command: .templateCreate, name: "dev", source: "base"))
        host.manager.prepareUserData = { _, _, _ in
            throw GuestPreparation.AttachedDisk(errorDescription: "Ejection failed")
        }
        let request = Request(command: .createUserData, name: "child", source: "base")
        await #expect(throws: GuestPreparation.AttachedDisk.self) {
            try await host.manager.handle(request, image: nil)
        }
        let folder = host.root.appendingPathComponent("machines")
        let staged = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix(".branch-") }
        try #require(staged.count == 1)
        #expect(FileManager.default.fileExists(atPath: staged[0].appendingPathComponent("disk.img").path))
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("child").path))
        try await host.call(Request(command: .create, name: "child", source: "base"))
    }
}

extension DaemonTests {
    @Test("A reused VM name does not transfer job authority", arguments: [Request.Command.run, .stop, .rm])
    func staleJobInstance(_ command: Request.Command) async throws {
        var vm = sample()
        vm.instanceID = UUID()
        let host = try Host([vm])
        if command == .stop { try await host.call(Request(command: .run, name: "dev")) }
        let error = try await #require(throws: Failure.self) {
            try await host.call(Request(command: command, name: "dev", force: true,
                                        expectedInstance: UUID(), protocolVersion: guardedRequestVersion))
        }
        #expect(error.localizedDescription.contains("instance changed"))
        let current = try await host.status()
        #expect(current.machine.instanceID == vm.instanceID)
        #expect(current.state == (command == .stop ? "running" : "stopped"))
    }

    @Test("A guarded clone returns the UUID used for disposal")
    func guardedClone() async throws {
        var vm = sample(firstBoot: true)
        vm.instanceID = UUID()
        let host = try Host([vm])
        try await host.call(Request(command: .templateCreate, name: "dev", source: "base"))
        var request = Request(command: .create, name: "worker", source: "base", ephemeral: true,
                              expectedInstance: UUID(), protocolVersion: guardedRequestVersion)
        await #expect(throws: Failure.self) { try await host.call(request) }
        request.expectedInstance = vm.instanceID
        let reply = try await host.call(request)
        let instance = try #require(reply.machines.first?.machine.instanceID)
        #expect(instance != vm.instanceID)
        #expect(try await host.status("worker").machine.instanceID == instance)
        var remove = Request(command: .rm, name: "worker", force: true, expectedInstance: instance)
        await #expect(throws: Failure.self) { try await host.call(remove) }
        remove.protocolVersion = guardedRequestVersion
        try await host.call(remove)
        await #expect(throws: Failure.self) { try await host.status("worker") }
    }
}
