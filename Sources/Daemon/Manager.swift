import Foundation
import Virtualization
import Security

/// Owns the VM library and coordinates runtime changes on the main actor.
///
/// Each active machine has a ``GuestRuntime``. The manager serializes mutations for each name while allowing inventory queries to observe progress. Only the daemon owns live virtualization objects.
@MainActor
final class Manager: NSObject, @preconcurrency VZVirtualMachineDelegate {
    private let home: URL
    private var location: LibraryLocation?
    private var root: URL { location?.url ?? home }
    private let activity: Activity
    private var starts = [String: Date]()
    private var volumes: URL { root.appendingPathComponent("volumes") }
    private var attached = [String: [String]]()
    private func releaseRuntime(_ name: String) {
        attached[name] = nil
        live[name] = nil
    }
    private let operatorID: uid_t
    private var images: URL { root.appendingPathComponent("images") }
    private var machines: URL { root.appendingPathComponent("machines") }
    private var templates: URL { root.appendingPathComponent("templates") }
    private var snapshots: URL { root.appendingPathComponent("snapshots") }
    private var records = [String: Machine]()
    private var live = [String: any GuestRuntime]()
    private let makeGuest: (Hardware, Machine) throws -> any GuestRuntime
    private let fetchImage: (URL) async throws -> URL
    private let routes: () throws -> [Network.Route]
    private let maintenance: () -> Bool
    private var busy = Set<String>()
    private var errors = [String: String]()
    private var installing: Guest?
    private var fetching = false

    /// Opens the machine library and loads its saved records.
    ///
    /// - Parameters:
    ///   - root: The service home containing the library selection and event journal.
    ///   - operatorID: Operator UID authorized to offer read-only installation directories.
    ///   - makeGuest: A factory for the machine's runtime and virtual hardware.
    ///   - fetchImage: A provider for the latest compatible restore image.
    ///   - routes: A provider of IPv4 destinations to avoid when allocating subnets.
    ///   - maintenance: A check for operations restricted during installer maintenance.
    /// - Throws: An error if the service cannot validate or open its storage.
    init(root: URL, operatorID: uid_t = geteuid(),
         makeGuest: @escaping (Hardware, Machine) throws -> any GuestRuntime = { try $0.makeVM($1) },
         fetchImage: @escaping (URL) async throws -> URL = Images.latest,
         routes: @escaping () throws -> [Network.Route] = Network.routes,
         maintenance: @escaping () -> Bool = { false }) throws {
        self.makeGuest = makeGuest
        self.fetchImage = fetchImage
        self.routes = routes
        self.maintenance = maintenance
        self.home = root
        self.operatorID = operatorID
        self.activity = Activity(root: root)
        let marker = root.appendingPathComponent("storage.json")
        if FileManager.default.fileExists(atPath: marker.path) {
            location = try JSONDecoder().decode(LibraryLocation.self, from: Data(contentsOf: marker))
            try location?.check()
        }
        super.init()
        let fm = FileManager.default
        for directory in [images, machines, templates, snapshots, volumes] {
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

    /// Checks whether a name is safe for use as a machine or catalog identifier.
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
            // A live VM can reach .stopped before the delegate delivers the outcome.
            case .stopped: return starts[name] == nil ? "starting" : "stopping"
            case .error: return "error"
            default: return "transitioning"
            }
        } ?? "stopped"
        return Status(machine: machine, state: state, lastError: errors[name], startedAt: live[name] == nil ? nil : starts[name])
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
        try checkResources(request.cpus, request.memory)
        if let source = request.source { return try instantiate(request, source: source, image: image) }
        try checkCapacity(request.guest)
        installing = request.guest
        defer { installing = nil }
        guard try LibraryStorage.available(root) > 512 * 1024 * 1024 else { throw Failure("Less than 512 MiB available on the VM volume.") }
        Activity.current?(JobProgress(stage: "Preparing VM storage"))
        let stage = machines.appendingPathComponent(".install-\(UUID().uuidString)")
        let fm = FileManager.default
        try fm.createDirectory(at: stage, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: stage) }
        let hardware = Hardware(folder: stage)
        var cpu = request.cpus ?? 4
        var memory = request.memory ?? Machine.defaultMemoryGiB * gib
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
            let metadata = try await VZMacOSRestoreImage.image(from: ipsw)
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
            try checkResources(cpu, memory)
            Activity.current?(JobProgress(stage: "Creating virtual disk"))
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
        let record = Machine(name: name, guest: request.guest, user: request.user, cpus: cpu,
                             memory: memory, disk: disk, mac: VZMACAddress.randomLocallyAdministered().string,
                             subnet: try Network.allocate(excluding: excluded, destinations: destinations),
                             firstBoot: request.guest == .macos, account: request.account, ephemeral: request.ephemeral, instanceID: UUID())
        Activity.current?(JobProgress(stage: "Reserving private network"))
        let vm = try makeGuest(hardware, record)
        if let restore {
            Activity.current?(JobProgress(stage: "Installing macOS"))
            try await vm.install(from: restore)
            if image != nil { try fm.removeItem(at: restore) }
        }
        try save(record, to: stage)
        try fm.moveItem(at: stage, to: folder(name))
        records[name] = record
        return Response(message: "Created \(name). Start with spook run \(name).")
    }

    // MARK: - Request handling

    /// Validates and dispatches one versioned service operation.
    ///
    /// Read-only queries bypass activity logging. A successful graceful stop means the framework accepted the request.
    /// Observe ``guestDidStop(_:)`` or a later stopped status before reusing the disk.
    ///
    /// - Parameters:
    ///   - request: The decoded command and its options.
    ///   - image: An open restore or disk image supplied by the client.
    /// - Returns: Output and observations for the selected command.
    /// - Throws: A validation, storage, or runtime error if the operation cannot complete.
    func handle(_ request: Request, image: FileHandle?) async throws -> Response {
        guard (request.protocolVersion ?? 1) == 1 else { throw Failure("Unsupported XPC protocol version.") }
        try location?.check()
        switch request.command {
        case .events: return Response(events: activity.events)
        case .progress: return Response(progress: activity.progress(request.operation))
        case .info, .ps, .inspect, .templateList, .snapshotList, .images, .diskUsage:
            return try await dispatch(request, image: image)
        default:
            if request.dryRun == true {
                guard [.prune, .storage].contains(request.command) else { throw Failure("Unsupported preview.") }
                return try await dispatch(request, image: image)
            }
            return try await activity.perform(request) { try await dispatch(request, image: image) }
        }
    }

    private func checkResources(_ cpus: Int?, _ memory: UInt64?) throws {
        let limits = VZVirtualMachineConfiguration.self
        if let cpus, !(limits.minimumAllowedCPUCount...limits.maximumAllowedCPUCount).contains(cpus) {
            throw Failure("Choose between \(limits.minimumAllowedCPUCount) and \(limits.maximumAllowedCPUCount) virtual CPUs.")
        }
        let mib: UInt64 = 1 << 20
        if let memory, !(limits.minimumAllowedMemorySize...limits.maximumAllowedMemorySize).contains(memory) || !memory.isMultiple(of: mib) {
            throw Failure("Choose a whole number of MiB between \(limits.minimumAllowedMemorySize / mib) and \(limits.maximumAllowedMemorySize / mib).")
        }
    }

    private func dispatch(_ request: Request, image: FileHandle?) async throws -> Response {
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
            """ + (locked ? "\nMaintenance      " + (idle ? "ready" : "busy") : ""), volumeFree: try? LibraryStorage.available(root), storagePath: root.path,
                storageWritable: FileManager.default.isWritableFile(atPath: root.path),
                virtualizationEntitled: enabled("com.apple.security.virtualization"),
                vmnetEntitled: enabled("com.apple.developer.networking.vmnet"))
        case .volumeCreate, .volumeList, .volumeRemove: return try volume(request)
        case .storage: return try selectLibrary(request)
        case .images, .imageRemove, .prune, .diskUsage: return try storageReport(request)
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
            try requireEntry(templates.appendingPathComponent(name))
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
        case .diskInspect:
            guard live[name] == nil else { throw Failure("Stop the machine before inspecting its disk.") }
            return Response(disks: try Disks.inspect(folder(name), count: record.layers ?? 0))
        case .run, .runAttached:
            guard live[name] == nil else { throw Failure("\(name) is already active.") }
            try checkCapacity(record.guest)
            try checkResources(record.cpus, record.memory)
            let names = request.volumes ?? []
            guard Set(names).count == names.count else { throw Failure("Repeated data volume.") }
            let disks = try names.map { try availableVolume($0) }
            let share = try request.share.map(installationDirectory)
            let vm = try makeGuest(Hardware(folder: folder(name), dataDisks: disks, share: share), record)
            attached[name] = names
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
                if vm.state == .stopped || vm.state == .error { releaseRuntime(name) }
                throw error
            }
            starts[name] = Date()
            let hint = record.account?.remoteLogin == false ? " Remote Login disabled." : " SSH may take a few minutes."
            return Response(message: "Started \(name) (\(record.ip))." + hint)
        case .rm:
            guard live[name] == nil, request.force else { throw Failure("Stop the machine and confirm removal first.") }
            try removeMachine(name)
            return Response(message: "Removed \(name).")
        case .pause, .resume, .stop:
            guard let vm = live[name] else { throw Failure("\(name) is stopped.") }
            if request.command == .pause {
                guard vm.canPause else { throw Failure("Cannot pause \(name) in its current state.") }
                try await vm.pause()
                return Response(message: "Paused \(name).")
            }
            if request.command == .resume {
                guard vm.canResume else { throw Failure("Cannot resume \(name) in its current state.") }
                try await vm.resume()
                return Response(message: "Resumed \(name).")
            }
            if request.force {
                guard vm.canStop else { throw Failure("Cannot power off \(name) in its current state.") }
                try await vm.stop()
                try stopped(name)
                return Response(message: record.ephemeral == true ? "Removed \(name)." : "Stopped \(name).")
            }
            guard vm.canRequestStop else {
                if vm.state == .paused { throw Failure("Resume \(name) before requesting shutdown.") }
                throw Failure("Cannot request shutdown of \(name) in its current state.")
            }
            try vm.requestStop()
            let hint = record.guest == .macos ? " macOS may ask for confirmation in the guest." : ""
            return Response(message: "Requested shutdown of \(name)." + hint)
        default: throw Failure("Unsupported command.")
        }
    }

    // MARK: - Virtual machine delegate

    /// Handles Virtualization's confirmation that the guest operating system stopped.
    func guestDidStop(_ virtualMachine: VZVirtualMachine) {
        guestStopped(virtualMachine)
    }

    /// Finalizes the matching runtime and removes its files if the VM was ephemeral.
    ///
    /// A stale callback from a replaced runtime is ignored.
    func guestStopped(_ runtime: any GuestRuntime) {
        if let name = live.first(where: { $0.value === runtime })?.key {
            do { try stopped(name) } catch { errors[name] = error.localizedDescription }
        }
    }

    /// Records an abnormal stop and releases the runtime while preserving the machine for diagnosis.
    func virtualMachine(_ virtualMachine: VZVirtualMachine, didStopWithError error: Error) {
        if let name = live.first(where: { $0.value === virtualMachine })?.key {
            activity.record(name, "runtime", "failed")
            starts[name] = nil
            errors[name] = error.localizedDescription
            releaseRuntime(name)
        }
    }
}

// MARK: - Storage and cleanup

extension Manager {
    private func requireEntry(_ url: URL, snapshotOf vm: String? = nil) throws {
        do { _ = try FileManager.default.attributesOfItem(atPath: url.path) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            if let vm { throw Failure("Unknown snapshot '\(url.lastPathComponent)' for \(vm). Run spook snapshot list \(vm).") }
            throw Failure("Unknown template '\(url.lastPathComponent)'. Run spook template list.")
        }
    }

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
        if live[name] != nil { activity.record(name, "runtime", "stopped") }
        starts[name] = nil
        releaseRuntime(name)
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
        if request.command == .snapshotRemove || request.command == .snapshotRestore { try requireEntry(target, snapshotOf: name) }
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
        try requireEntry(template)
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
        let child = Machine(name: request.name, guest: base.guest,
                            user: base.firstBoot && request.account != nil ? request.user : base.user,
                            cpus: request.cpus ?? base.cpus, memory: request.memory ?? base.memory, disk: base.disk,
                            mac: VZMACAddress.randomLocallyAdministered().string,
                            subnet: try Network.allocate(excluding: used, destinations: routes),
                            firstBoot: base.firstBoot, account: request.account ?? base.account,
                            layers: count + 1, template: source, ephemeral: request.ephemeral,
                            templateInstanceID: base.firstBoot ? nil : base.instanceID, instanceID: UUID())
        _ = try makeGuest(hardware, child)
        try save(child, to: stage)
        try FileManager.default.moveItem(at: stage, to: folder(child.name))
        records[child.name] = child
        let hint = child.guest == .macos && !child.firstBoot
            ? " This copy inherits credentials and SSH host keys. On a trusted network, run spook provision \(child.name) --rotate-host-keys after boot." : ""
        return Response(message: "Created \(child.name) from \(source)." + hint)
    }
}

// MARK: - Library administration

extension Manager {
    private func storageReport(_ request: Request) throws -> Response {
        if request.command == .diskUsage {
            let items = try [machines, templates, snapshots, images, volumes].map {
                try LibraryStorage.measure(URL(fileURLWithPath: $0.path, isDirectory: true))
            }
            return Response(message: "Shared APFS blocks can be counted more than once. Allocated size is not reclaimable space.",
                            files: items, volumeFree: try LibraryStorage.available(root))
        }
        let cached = try LibraryStorage.images(images)
        if request.command == .images {
            return Response(message: "Cached restore images", files: try cached.map(LibraryStorage.measure))
        }
        guard installing == nil, !fetching else { throw Failure("An image is in use. Retry after installation or download.") }
        if request.command == .imageRemove {
            guard request.force, let target = cached.first(where: { $0.lastPathComponent == request.name }) else {
                throw Failure("Select a cached image from spook image list and confirm with --yes.")
            }
            try FileManager.default.removeItem(at: target)
            return Response(message: "Removed \(request.name).")
        }
        let candidates = cached.dropFirst()
        let items = try candidates.map(LibraryStorage.measure)
        let apply = request.force && request.dryRun != true
        if apply { for file in candidates { try FileManager.default.removeItem(at: file) } }
        return Response(message: apply ? "Removed older cached images." : "Preview only. Keep the highest build and remove older IPSWs with --yes.",
                        files: items)
    }

    private func selectLibrary(_ request: Request) throws -> Response {
        guard installing == nil, !fetching, live.isEmpty, busy.isEmpty, records.isEmpty else {
            throw Failure("Storage selection requires an empty, idle library. Existing guests are never moved.")
        }
        let fm = FileManager.default
        for directory in [images, templates, machines, snapshots] {
            guard try fm.contentsOfDirectory(atPath: directory.path).isEmpty else {
                throw Failure("Current storage contains files. Refusing to hide existing data.")
            }
        }
        let marker = home.appendingPathComponent("storage.json")
        var selected: LibraryLocation?
        if let path = request.source {
            guard path.hasPrefix("/Volumes/"), !path.contains(".."), !path.contains("\n") else {
                throw Failure("Use an existing empty, private APFS folder under /Volumes/.")
            }
            let candidate = try LibraryLocation.validated(URL(fileURLWithPath: path, isDirectory: true))
            guard try fm.contentsOfDirectory(atPath: path).isEmpty else {
                throw Failure("Use an empty directory owned by the service account with mode 700.")
            }
            selected = candidate
        }
        let target = selected?.url ?? home
        if request.dryRun == true { return Response(message: "Would use \(target.path).") }
        for name in ["images","machines","templates","snapshots","volumes"] {
            try fm.createDirectory(at: target.appendingPathComponent(name), withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
        }
        if let selected { try JSONEncoder().encode(selected).write(to: marker, options: .atomic) }
        else if location != nil { try fm.removeItem(at: marker) }
        location = selected
        return Response(message: "Storage set to \(target.path).")
    }
}

extension Manager {
    private func installationDirectory(_ path: String) throws -> URL {
        let url = URL(fileURLWithPath: path, isDirectory: true)
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL.path
        let attributes = try FileManager.default.attributesOfItem(atPath: path)
        guard operatorID == geteuid(), path == resolved, path != "/",
              attributes[.type] as? FileAttributeType == .typeDirectory,
              (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == operatorID,
              ![root,home].contains(where: {
                  let base = $0.resolvingSymlinksInPath().path
                  return path == base || path.hasPrefix(base + "/") || base.hasPrefix(path + "/")
              }) else {
            throw Failure("Share a dedicated operator-owned directory outside the library. Service and operator must match.")
        }
        return url
    }

    private func holder(_ name: String) -> String? {
        attached.first { $0.value.contains(name) }?.key
    }

    private func availableVolume(_ name: String) throws -> URL {
        guard Self.validName(name) else { throw Failure("Invalid volume name.") }
        if let owner = holder(name) { throw Failure("Volume is attached to \(owner).") }
        let url = volumes.appendingPathComponent(name + ".asif")
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true else { throw Failure("Invalid data volume.") }
        return url
    }

    private func volume(_ request: Request) throws -> Response {
        let fm = FileManager.default
        if request.command == .volumeList {
            let files = try fm.contentsOfDirectory(at: volumes, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            let rows = try files.filter { $0.pathExtension == "asif" }.sorted { $0.path < $1.path }.map { url in
                var row = try Disks.details(url)
                row.machine = holder(url.deletingPathExtension().lastPathComponent)
                return row
            }
            return Response(disks: rows)
        }
        let name = request.name
        guard Self.validName(name) else { throw Failure("Invalid volume name.") }
        if request.command == .volumeRemove {
            guard request.force else { throw Failure("Confirm removal with --yes.") }
            try discard(availableVolume(name))
            return Response(message: "Removed volume \(name).")
        }
        guard let bytes = request.disk, bytes >= gib, bytes.isMultiple(of: gib) else {
            throw Failure("Supply a volume size in whole GiB.")
        }
        let stage = volumes.appendingPathComponent(".new-\(UUID()).asif")
        defer { try? fm.removeItem(at: stage) }
        try Disks.create(stage, size: bytes)
        try fm.moveItem(at: stage, to: volumes.appendingPathComponent(name + ".asif"))
        return Response(message: "Created unformatted volume \(name).")
    }
}
