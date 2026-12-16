import Foundation
import Testing
import Virtualization
@testable import SpookCore

@MainActor
private final class Runtime: GuestRuntime {
    var state = VZVirtualMachine.State.stopped
    var setup: VZMacGuestProvisioningOptions?
    var stopRequested = false
    var failBoot = false

    func boot(delegate: VZVirtualMachineDelegate, setup: VZMacGuestProvisioningOptions?) async throws {
        if failBoot { throw Failure("Boot failure") }
        self.setup = setup
        state = .running
    }
    func install(from image: URL) async throws { throw Failure("Unexpected real installation") }
    func requestStop() throws { stopRequested = true }
    func pause() async throws { state = .paused }
    func resume() async throws { state = .running }
    func stop() async throws { state = .stopped }
}

// Only the test listener accepts this unsigned test process. The production
// delegate's signing requirement remains mandatory for the system service.
private final class Endpoint: NSObject, NSXPCListenerDelegate {
    let service: Service
    init(_ manager: Manager) { service = Service(manager: manager, owner: geteuid()) }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: SpookService.self)
        connection.exportedObject = service
        connection.resume()
        return true
    }
}

@MainActor
private final class Host {
    let root: URL
    let endpoint: Endpoint
    let listener = NSXPCListener.anonymous()
    let runtime: Runtime

    init(_ machines: [Machine] = [sample()]) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("spook-tests-\(UUID())")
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
        let manager = try Manager(root: root, makeGuest: { _, vm in
            vm.name == "dev" ? runtime : Runtime()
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
        // NSXPCListenerEndpoint is immutable. Create and use the actual
        // connection exclusively on the blocking caller's dispatch queue.
        let destination = listener.endpoint
        // The synchronous CLI client must never block the daemon's MainActor.
        return try await withCheckedThrowingContinuation { reply in
            DispatchQueue.global().async {
                let connection = NSXPCConnection(listenerEndpoint: destination)
                reply.resume(with: Result { try exchange(request, image: image, over: connection, timeout: .now() + 10) })
            }
        }
    }

    func status(_ name: String = "dev") async throws -> Status {
        let response = try await call(Request(command: .inspect, name: name))
        return try #require(response.machines.first)
    }
}

@MainActor
@Suite("spookd public XPC interface")
struct DaemonTests {
    @Test func maintenanceBlocksStartsAndReportsPausedGuests() async throws {
        let h = try Host()
        let gate = h.root.appendingPathComponent("maintenance")
        let manager = try Manager(root: h.root, makeGuest: { _, _ in Runtime() },
                                  routes: { [] }, maintenance: { FileManager.default.fileExists(atPath: gate.path) })
        try Data().write(to: gate)
        let ready = try await manager.handle(Request(command: .info), image: nil)
        #expect(ready.message.hasSuffix("Maintenance      ready"))
        await #expect(throws: Failure.self) {
            try await manager.handle(Request(command: .run, name: "dev"), image: nil)
        }
        try FileManager.default.removeItem(at: gate)
        _ = try await manager.handle(Request(command: .run, name: "dev"), image: nil)
        _ = try await manager.handle(Request(command: .pause, name: "dev"), image: nil)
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
                    var cli = CLI()
                    var lines = [String]()
                    cli.output = { lines.append($0) }
                    cli.transport = { request, image in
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
        #expect(info.message.contains(h.root.path))
        let image = try await h.call(Request(command: .image))
        #expect(image.message == "fixture.ipsw")
        let list = try await h.call(Request(command: .ps))
        #expect(list.machines.map(\.machine.name) == ["alpha", "zulu"])
        #expect(try await h.status("alpha").state == "stopped")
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

    @Test func provisioningAndFailureRecovery() async throws {
        var vm = sample(firstBoot: true)
        vm.account = Account(fullName: "CI Builder", remoteLogin: false, autoLogin: true, keys: [])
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

    @Test func snapshotsAndTemplates() async throws {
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
        #expect(one.mac != two.mac && one.ip != two.ip && one.hostAlias != two.hostAlias)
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

    @Test func fileHandleAcrossXPC() async throws {
        let h = try Host([])
        let url = try temporaryFile(String(repeating: "a", count: 4096))
        defer { try? FileManager.default.removeItem(at: url) }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        try await h.call(Request(command: .create, name: "imported", guest: .linux), image: file)
        let imported = try await h.status("imported")
        #expect(imported.machine.disk == 4096)
        #expect(!imported.machine.firstBoot)
        #expect(try Data(contentsOf: h.root.appendingPathComponent("machines/imported/disk.img")) == Data(contentsOf: url))
    }

    @Test func capacity() async throws {
        let h = try Host([sample("one"), sample("two"), sample("three")])
        try await h.call(Request(command: .run, name: "one"))
        try await h.call(Request(command: .run, name: "two"))
        await #expect(throws: Failure.self) { try await h.call(Request(command: .run, name: "three")) }
        try await h.call(Request(command: .stop, name: "two", force: true))
        try await h.call(Request(command: .run, name: "three"))
    }

    @Test(arguments: [Request.Command.pause, .resume, .stop, .rm, .snapshotRemove, .templateRemove])
    func rejectedOperations(_ command: Request.Command) async throws {
        let h = try Host()
        await #expect(throws: Failure.self) { try await h.call(Request(command: command, name: "dev", source: "x")) }
        #expect(try await h.status().state == "stopped")
    }

    @Test func malformedRequestRepliesOnce() async throws {
        let h = try Host()
        try await confirmation("Decode failure returned to client") { replied in
            let bytes: Data = await withCheckedContinuation { continuation in
                h.endpoint.service.perform(Data("{}".utf8), image: nil) {
                    replied()
                    continuation.resume(returning: $0)
                }
            }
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
    @Test func activityAndProtocol() async throws {
        let host = try Host([sample(firstBoot: true)])
        var old = Request(command: .ps)
        old.protocolVersion = nil
        #expect(try await host.call(old).machines.count == 1)
        old.protocolVersion = 99
        await #expect(throws: Failure.self) { try await host.call(old) }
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

    @Test func storageSafety() async throws {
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
        #expect(usage.files?.count == 4 && usage.volumeFree != nil)
        #expect(usage.files?.first?.logicalBytes ?? 0 >= 1024*1024)
        await #expect(throws: Failure.self) { try await host.call(Request(command:.imageRemove, name:"../config.json", force:true)) }
        await #expect(throws: Failure.self) { try await host.call(Request(command:.storage, source:"/tmp")) }
        let preview = try await host.call(Request(command:.prune,force:true,dryRun:true))
        #expect(preview.files?.map(\.name) == ["macOS-9.ipsw"])
        #expect(fm.fileExists(atPath: dir.appendingPathComponent("macOS-9.ipsw").path))
        try await host.call(Request(command:.prune,force:true))
        #expect(!fm.fileExists(atPath: dir.appendingPathComponent("macOS-9.ipsw").path))
        #expect(fm.fileExists(atPath: other.path))
        #expect(try await host.call(Request(command:.ps)).machines.count == 1)
    }
}
