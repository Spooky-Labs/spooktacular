import Foundation
import Virtualization
import Security

@MainActor
final class Manager: NSObject, @preconcurrency VZVirtualMachineDelegate {
    private let root: URL
    private var images: URL { root.appendingPathComponent("images") }
    private var machines: URL { root.appendingPathComponent("machines") }
    private var templates: URL { root.appendingPathComponent("templates") }
    private var snapshots: URL { root.appendingPathComponent("snapshots") }
    private var records = [String: Machine]()
    private var live = [String: any GuestRuntime]()
    private let makeGuest: (Hardware, Machine) throws -> any GuestRuntime
    private let fetchImage: (URL) async throws -> URL
    private let routes: () throws -> [String]
    private let maintenance: () -> Bool
    private var busy = Set<String>()
    private var errors = [String: String]()
    private var installing: Guest?
    private var fetching = false

    init(root: URL,
         makeGuest: @escaping (Hardware, Machine) throws -> any GuestRuntime = { try $0.makeVM($1) },
         fetchImage: @escaping (URL) async throws -> URL = Images.latest,
         routes: @escaping () throws -> [String] = Network.routes,
         maintenance: @escaping () -> Bool = { false }) throws {
        self.makeGuest = makeGuest
        self.fetchImage = fetchImage
        self.routes = routes
        self.maintenance = maintenance
        self.root = root
        super.init()
        let fm = FileManager.default
        for directory in [images, machines, templates, snapshots] {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        for folder in try fm.contentsOfDirectory(at: machines, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) {
            let data = try Data(contentsOf: folder.appendingPathComponent("config.json"))
            let record = try JSONDecoder().decode(Machine.self, from: data)
            guard record.name == folder.lastPathComponent, Self.validName(record.name) else {
                throw Failure("Invalid machine record in \(folder.path)")
            }
            records[record.name] = record
        }
    }

    // MARK: - Machine records and capacity

    static func validName(_ name: String) -> Bool {
        name.wholeMatch(of: #/[a-z][a-z0-9_-]{0,62}/#) != nil
    }

    private func folder(_ name: String) -> URL { machines.appendingPathComponent(name) }

    private func save(_ machine: Machine, to directory: URL) throws {
        let data = try JSONEncoder().encode(machine)
        try data.write(to: directory.appendingPathComponent("config.json"), options: .atomic)
    }

    private func status(_ machine: Machine) -> Status {
        let name = machine.name
        let state = live[name].map { vm in
            switch vm.state {
            case .running: return "running"
            case .paused: return "paused"
            case .pausing: return "pausing"
            case .resuming: return "resuming"
            case .starting: return "starting"
            case .stopping: return "stopping"
            case .stopped: return "stopped"
            case .error: return "error"
            default: return "transitioning"
            }
        } ?? "stopped"
        return Status(machine: machine, state: state, lastError: errors[name])
    }

    private func checkCapacity(_ guest: Guest) throws {
        let count = live.keys.filter { records[$0]?.guest == .macos }.count
        if guest == .macos && count + (installing == .macos ? 1 : 0) >= 2 {
            throw Failure("Two macOS guests are already active. Stop one before starting or installing another.")
        }
    }

    // MARK: - Image retrieval and VM creation

    private func latest() async throws -> URL {
        guard !fetching else { throw Failure("An image download is already in progress.") }
        fetching = true
        defer { fetching = false }
        return try await fetchImage(images)
    }

    private func create(_ request: Request, image: FileHandle?) async throws -> Response {
        let name = request.name
        guard records[name] == nil, installing == nil else {
            throw Failure("Machine already exists or another installation is in progress.")
        }
        guard Self.validName(request.user) else { throw Failure("Invalid guest username.") }
        if let account = request.account {
            guard request.guest == .macos, account.remoteLogin || account.keys.isEmpty,
                  account.fullName.map({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.contains("\0") }) ?? true
            else { throw Failure("Check macOS account options. SSH keys require Remote Login.") }
        }
        if let source = request.source { return try instantiate(request, source: source, image: image) }
        try checkCapacity(request.guest)
        installing = request.guest
        defer { installing = nil }
        let stage = machines.appendingPathComponent(".install-\(UUID().uuidString)")
        let fm = FileManager.default
        try fm.createDirectory(at: stage, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: stage) }
        let hardware = Hardware(folder: stage)
        var cpu = request.cpus ?? 4
        var memory = request.memory ?? 8 * gib
        var disk = request.disk ?? 64 * gib
        var restore: URL?
        switch request.guest {
        case .macos:
            let ipsw: URL
            if let image {
                ipsw = stage.appendingPathComponent("source.ipsw")
                try await Images.copy(image, to: ipsw)
            } else {
                ipsw = try await latest()
            }
            let metadata = try await Images.load(ipsw)
            guard metadata.operatingSystemVersion.majorVersion >= 27,
                  let requirements = metadata.mostFeaturefulSupportedConfiguration else {
                throw Failure("A compatible macOS 27 or later IPSW is required.")
            }
            let minimumCPU = requirements.minimumSupportedCPUCount
            let minimumRAM = requirements.minimumSupportedMemorySize
            if request.cpus == nil { cpu = max(cpu, minimumCPU) }
            if request.memory == nil { memory = max(memory, minimumRAM) }
            guard cpu >= minimumCPU, memory >= minimumRAM, disk > 0, disk <= UInt64(Int64.max) else {
                throw Failure("Image requires at least \(minimumCPU) CPUs and \(minimumRAM / (1 << 20)) MiB of memory. Check disk size too.")
            }
            try hardware.initializeMac(requirements.hardwareModel, size: disk)
            restore = ipsw
        case .linux:
            guard let image, request.disk == nil else {
                throw Failure("Linux needs an installed ARM64 EFI raw disk. Its size is inherited.")
            }
            try await Images.copy(image, to: hardware.disk)
            guard let size = try fm.attributesOfItem(atPath: hardware.disk.path)[.size] as? NSNumber else { throw Failure("Missing disk size.") }
            disk = size.uint64Value
            _ = try VZEFIVariableStore(creatingVariableStoreAt: hardware.variables)
        }
        let destinations = try routes()
        let excluded = Set(records.values.map(\.subnet))
        var record = Machine(name: name, guest: request.guest, user: request.user, cpus: cpu,
                             memory: memory, disk: disk, mac: VZMACAddress.randomLocallyAdministered().string,
                             subnet: try Network.allocate(excluding: excluded, destinations: destinations),
                             firstBoot: request.guest == .macos, account: request.account, ephemeral: request.ephemeral, instanceID: UUID())
        let vm = try Network.reserve(&record, excluding: excluded, destinations: destinations) {
            try makeGuest(hardware, $0)
        }
        if let restore {
            try await vm.install(from: restore)
            if image != nil { try fm.removeItem(at: restore) }
        }
        try save(record, to: stage)
        try fm.moveItem(at: stage, to: folder(name))
        records[name] = record
        return Response(message: "Created \(name). Start with spook run \(name).")
    }

    // MARK: - Request handling

    func handle(_ request: Request, image: FileHandle?) async throws -> Response {
        let name = request.name
        // The root-owned installer holds this gate from before its status
        // request until launchd has removed the job. Check on the same actor
        // as VM creation so a concurrent start cannot slip past an idle check.
        let locked = maintenance()
        if locked && ![.info, .ps, .inspect].contains(request.command) {
            throw Failure("Service maintenance in progress. Retry after installation finishes.")
        }
        switch request.command {
        case .info:
            let idle = live.isEmpty && busy.isEmpty && installing == nil && !fetching
            let task = SecTaskCreateFromSelf(nil)
            func enabled(_ key: String) -> Bool {
                guard let task else { return false }
                return SecTaskCopyValueForEntitlement(task, key as CFString, nil) as? Bool == true
            }
            return Response(message: """
            Service          spookd \(spookVersion) online
            Virtualization   \(enabled("com.apple.security.virtualization") ? "entitled" : "missing entitlement")
            vmnet            \(enabled("com.apple.developer.networking.vmnet") ? "entitled" : "missing entitlement")
            Active machines  \(live.count)
            Storage          \(root.path)
            """ + (locked ? "\nMaintenance      " + (idle ? "ready" : "busy") : ""))
        case .templateList:
            return try catalog(templates)
        case .ps:
            return Response(machines: records.values.sorted { $0.name < $1.name }.map(status))
        case .image:
            return Response(message: try await latest().lastPathComponent)
        default: break
        }
        guard Self.validName(name) else { throw Failure("Use a lowercase machine name starting with a letter, up to 63 characters.") }
        if request.command == .create { return try await create(request, image: image) }
        if request.command == .templateRemove {
            guard request.force else { throw Failure("Confirm with --yes.") }
            try discard(templates.appendingPathComponent(name))
            return Response(message: "Removed template \(name).")
        }
        guard var record = records[name] else { throw Failure("Unknown machine '\(name)'.") }
        if request.command == .inspect { return Response(machines: [status(record)]) }
        guard busy.insert(name).inserted else { throw Failure("\(name) is busy.") }
        defer { busy.remove(name) }
        switch request.command {
        case .templateCreate, .snapshotList, .snapshotCreate, .snapshotRemove, .snapshotRestore:
            return try capture(request, machine: record)
        case .run:
            guard live[name] == nil else { throw Failure("\(name) is already active.") }
            try checkCapacity(record.guest)
            let vm = try makeGuest(Hardware(folder: folder(name)), record)
            live[name] = vm
            errors[name] = nil
            do {
                if record.firstBoot {
                    guard let password = request.password, !password.isEmpty else {
                        throw Failure("First boot requires a guest password.")
                    }
                    let setup = VZMacGuestProvisioningOptions()
                    setup.username = record.user
                    setup.fullName = record.account?.fullName ?? record.user
                    setup.password = password
                    setup.enablesRemoteLogin = record.account?.remoteLogin ?? true
                    setup.logsInAutomatically = record.account?.autoLogin ?? false
                    try await vm.boot(delegate: self, setup: setup)
                    record.firstBoot = false
                    try save(record, to: folder(name))
                    records[name] = record
                } else {
                    try await vm.boot(delegate: self, setup: nil)
                }
            } catch {
                if vm.state == .stopped || vm.state == .error { live[name] = nil }
                throw error
            }
            let hint = record.account?.remoteLogin == false ? " Remote Login disabled." : " SSH may take a few minutes."
            return Response(message: "Started \(name) (\(record.ip))." + hint)
        case .rm:
            guard live[name] == nil, request.force else { throw Failure("Stop the machine and confirm removal first.") }
            try removeMachine(name)
            return Response(message: "Removed \(name).")
        case .pause, .resume, .stop:
            guard let vm = live[name] else { throw Failure("\(name) is stopped.") }
            if request.command == .pause {
                try await vm.pause()
                return Response(message: "Paused \(name).")
            }
            if request.command == .resume {
                try await vm.resume()
                return Response(message: "Resumed \(name).")
            }
            if request.force {
                try await vm.stop()
                try stopped(name)
                return Response(message: record.ephemeral == true ? "Removed \(name)." : "Stopped \(name).")
            }
            try vm.requestStop()
            return Response(message: "Requested shutdown of \(name).")
        default: throw Failure("Unsupported command.")
        }
    }

    // MARK: - Virtual machine delegate

    func guestDidStop(_ virtualMachine: VZVirtualMachine) {
        if let name = live.first(where: { $0.value === virtualMachine })?.key {
            do { try stopped(name) } catch { errors[name] = error.localizedDescription }
        }
    }

    func virtualMachine(_ virtualMachine: VZVirtualMachine, didStopWithError error: Error) {
        if let name = live.first(where: { $0.value === virtualMachine })?.key {
            errors[name] = error.localizedDescription
            live[name] = nil
        }
    }
}

// MARK: - Storage and cleanup

extension Manager {
    private func discard(_ url: URL) throws {
        let tomb = url.deletingLastPathComponent().appendingPathComponent(".removed-\(UUID())")
        try FileManager.default.moveItem(at: url, to: tomb)
        try FileManager.default.removeItem(at: tomb)
    }

    private func removeMachine(_ name: String) throws {
        let history = snapshots.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: history.path) { try discard(history) }
        try discard(folder(name))
        records[name] = nil
        errors[name] = nil
    }

    private func stopped(_ name: String) throws {
        live[name] = nil
        if records[name]?.ephemeral == true { try removeMachine(name) }
    }

    private func readRecord(_ url: URL) throws -> Machine {
        try JSONDecoder().decode(Machine.self, from: Data(contentsOf: url.appendingPathComponent("config.json")))
    }

    private func catalog(_ directory: URL) throws -> Response {
        let entries = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil,
                                                                 options: .skipsHiddenFiles)
        return Response(message: try entries.sorted { $0.path < $1.path }.map {
            let machine = try readRecord($0)
            return "\($0.lastPathComponent)\t\(machine.guest.rawValue)\t\(machine.firstBoot ? "unprovisioned" : "provisioned")"
        }.joined(separator: "\n"))
    }

    // MARK: - Snapshots and templates

    private func capture(_ request: Request, machine: Machine) throws -> Response {
        let fm = FileManager.default
        let name = machine.name
        let history = snapshots.appendingPathComponent(name)
        try fm.createDirectory(at: history, withIntermediateDirectories: true)
        if request.command == .snapshotList { return try catalog(history) }
        guard let label = request.source, Self.validName(label) else { throw Failure("Invalid template or snapshot name.") }
        let template = request.command == .templateCreate
        let target = (template ? templates : history).appendingPathComponent(label)
        if request.command == .snapshotRemove {
            guard request.force else { throw Failure("Confirm with --yes.") }
            try discard(target)
            return Response(message: "Removed snapshot \(label).")
        }
        guard live[name] == nil else { throw Failure("Shut down \(name) before capturing or restoring it.") }
        let staged = root.appendingPathComponent(".capture-\(UUID())")
        defer { try? fm.removeItem(at: staged) }
        if request.command == .snapshotRestore {
            guard request.force else { throw Failure("Restore replaces the current disk. Confirm with --yes.") }
            let restored = try readRecord(target)
            guard restored.name == name, restored.instanceID == machine.instanceID, restored.mac == machine.mac else {
                throw Failure("Snapshot belongs to another VM.")
            }
            try Disks.clone(target, to: staged)
            _ = try Disks.attachment(staged, count: restored.layers ?? 0)
            guard renamex_np(staged.path, folder(name).path, UInt32(RENAME_SWAP)) == 0 else {
                throw Failure("Could not atomically restore snapshot.")
            }
            records[name] = restored
            errors[name] = nil
            return Response(message: "Restored \(name) from \(label).")
        }
        guard !fm.fileExists(atPath: target.path) else { throw Failure("That name is already in use.") }
        try Disks.clone(folder(name), to: staged)
        try fm.moveItem(at: staged, to: target)
        return Response(message: "Created \(template ? "template" : "snapshot") \(label).")
    }

    private func instantiate(_ request: Request, source: String, image: FileHandle?) throws -> Response {
        guard Self.validName(source), image == nil, request.disk == nil else {
            throw Failure("Use a valid template name without an image or disk size.")
        }
        let template = templates.appendingPathComponent(source)
        let base = try readRecord(template)
        guard base.firstBoot || request.account == nil else {
            throw Failure("A provisioned template inherits its existing account.")
        }
        let stage = machines.appendingPathComponent(".branch-\(UUID())")
        defer { try? FileManager.default.removeItem(at: stage) }
        try Disks.clone(template, to: stage)
        let count = base.layers ?? 0
        try Disks.branch(stage, count: count)
        let hardware = Hardware(folder: stage)
        if base.guest == .macos {
            try VZMacMachineIdentifier().dataRepresentation.write(to: hardware.identifier, options: .atomic)
        }
        let routes = try self.routes()
        let used = Set(records.values.map(\.subnet))
        var child = Machine(name: request.name, guest: base.guest,
                            user: base.firstBoot && request.account != nil ? request.user : base.user,
                            cpus: request.cpus ?? base.cpus, memory: request.memory ?? base.memory, disk: base.disk,
                            mac: VZMACAddress.randomLocallyAdministered().string,
                            subnet: try Network.allocate(excluding: used, destinations: routes),
                            firstBoot: base.firstBoot, account: request.account ?? base.account,
                            layers: count + 1, template: source, ephemeral: request.ephemeral, instanceID: UUID())
        _ = try Network.reserve(&child, excluding: used, destinations: routes) { try makeGuest(hardware, $0) }
        try save(child, to: stage)
        try FileManager.default.moveItem(at: stage, to: folder(child.name))
        records[child.name] = child
        return Response(message: "Created \(child.name) from \(source).")
    }
}
