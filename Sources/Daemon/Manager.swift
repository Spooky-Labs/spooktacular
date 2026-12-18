import Foundation
import Virtualization
import Security

/// Owns the VM library and coordinates runtime changes on the main actor.
///
/// Each active machine has a ``GuestRuntime``. The manager serializes mutations for each name while allowing inventory queries to observe progress. Only the daemon owns live virtualization objects.
@MainActor
final class Manager: NSObject, @preconcurrency VZVirtualMachineDelegate {
    private let home: URL
    private var placements = [String: GuestStorage]()
    private var placing = false
    private nonisolated let resolveMount: @Sendable (String) throws -> LibraryLocation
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
    private var activeInstall: (name: String, job: InstallJob)?
    private let checkSpace: @Sendable (URL) throws -> UInt64
    private var fetching = false

    /// Opens the machine library and loads its saved records.
    ///
    /// - Parameters:
    ///   - root: The service home containing the library selection and event journal.
    ///   - operatorID: Operator UID authorized to offer read-only installation directories.
    ///   - makeGuest: A factory for the machine's runtime and virtual hardware.
    ///   - fetchImage: A provider for the latest compatible restore image.
    ///   - routes: A provider of IPv4 destinations to avoid when allocating subnets.
    ///   - resolveMount: Resolves an independently mounted APFS filesystem.
    ///   - checkSpace: Free bytes on each installation volume.
    ///   - maintenance: A check for operations restricted during installer maintenance.
    /// - Throws: An error if the service cannot validate or open its storage.
    init(root: URL, operatorID: uid_t = geteuid(),
         makeGuest: @escaping (Hardware, Machine) throws -> any GuestRuntime = { try $0.makeVM($1) },
         fetchImage: @escaping (URL) async throws -> URL = Images.latest,
         routes: @escaping () throws -> [Network.Route] = Network.routes,
         resolveMount: @escaping @Sendable (String) throws -> LibraryLocation = GuestStorage.mounted,
         checkSpace: @escaping @Sendable (URL) throws -> UInt64 = LibraryStorage.available,
         maintenance: @escaping () -> Bool = { false }) throws {
        self.checkSpace = checkSpace
        self.resolveMount = resolveMount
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
        if fm.fileExists(atPath: registry.path) {
            placements = try JSONDecoder().decode([String: GuestStorage].self, from: Data(contentsOf: registry))
            for (name, entry) in placements {
                guard Self.validName(name), name == entry.machine.name, records[name] == nil else {
                    throw Failure("Conflicting VM registration.")
                }
                records[name] = entry.machine
            }
        }
    }

    // MARK: - Machine records and capacity

    /// Checks whether a name is safe for use as a machine or catalog identifier.
    nonisolated static func validName(_ name: String) -> Bool {
        name.wholeMatch(of: #/[a-z][a-z0-9_-]{0,62}/#) != nil
    }

    private func folder(_ name: String) -> URL { placements[name]?.folder ?? machines.appendingPathComponent(name) }

    private func save(_ machine: Machine, to directory: URL) throws {
        let data = try JSONEncoder().encode(machine)
        try data.write(to: directory.appendingPathComponent("config.json"), options: .atomic)
    }

    private func inventory(_ selected: [Machine]) async -> [Status] {
        let entries = placements
        return await withTaskGroup(of: (String, Machine?).self) { group in
            for machine in selected {
                if let entry = entries[machine.name] {
                    group.addTask {
                        let refreshed = try? await StorageIO.read(timeout: .seconds(2)) { try self.current(entry) }
                        return (machine.name, refreshed)
                    }
                }
            }
            var refreshed = [String: Machine]()
            for await (name, value) in group { refreshed[name] = value }
            return selected.compactMap { old in
                guard let machine = records[old.name], machine.instanceID == old.instanceID else { return nil }
                let current = entries[old.name]?.mount.volume == placements[old.name]?.mount.volume
                return status(machine, refreshed: current ? refreshed[old.name] : nil)
            }
        }
    }

    private func status(_ machine: Machine, refreshed: Machine?) -> Status {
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
        let placement = placements[name]
        let unavailable = placement != nil && refreshed == nil
        return Status(machine: refreshed ?? machine, state: unavailable && live[name] == nil ? "unavailable" : state,
                      lastError: unavailable ? "Check the registered storage volume for \(name)." : errors[name],
                      startedAt: live[name] == nil ? nil : starts[name], storageMount: placement?.mount.url.path,
                      storageUUID: placement?.mount.volume)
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
        let mount: LibraryLocation?
        let parent: URL
        if request.command == .createPlaced {
            guard request.ephemeral != true else { throw Failure("Dedicated storage requires a persistent VM.") }
            let target = try await destination(request)
            parent = try await prepare(target, preview: false)
            mount = target
        } else {
            mount = nil
            parent = machines
        }
        // Destination preparation suspended the actor. Recheck the global slot before claiming it.
        guard installing == nil else { throw Failure("Another installation is in progress.") }
        if let source = request.source { return try await instantiate(request, source: source, image: image, parent: parent, mount: mount) }
        try checkCapacity(request.guest)
        installing = request.guest
        defer { installing = nil }
        var paths = [parent]
        if request.guest == .macos && image == nil {
            paths += [images, FileManager.default.temporaryDirectory]
        }
        let job = InstallJob(paths: paths, available: checkSpace)
        activeInstall = (name, job)
        defer { activeInstall = nil }
        return try await job.run {
            try await self.install(request, image: image, parent: parent, mount: mount)
        }
    }

    private func install(_ request: Request, image: FileHandle?, parent: URL, mount: LibraryLocation?) async throws -> Response {
        let name = request.name
        Activity.current?(JobProgress(stage: "Preparing VM storage"))
        let stage = parent.appendingPathComponent(".install-\(UUID().uuidString)")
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
            try Task.checkCancellation()
            let metadata = try await VZMacOSRestoreImage.image(from: ipsw)
            try Task.checkCancellation()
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
        // Publication is synchronous on the VM actor after this final cancellation point.
        try Task.checkCancellation()
        try save(record, to: stage)
        try publish(record, stage: stage, mount: mount)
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
        case .info, .ps, .inspect, .storageCheck, .templateList, .snapshotList, .images, .diskUsage:
            return try await dispatch(request, image: image)
        default:
            if request.dryRun == true {
                guard [.prune, .storage, .storageMove, .storageAttach, .storageDetach].contains(request.command) else { throw Failure("Unsupported preview.") }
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
        case .storageCheck:
            guard let path = request.storageMount else { throw Failure("Specify --storage /Volumes/NAME.") }
            let expected = placements.values.first { $0.mount.url.path == path }?.mount.volume
            return try await StorageIO.read {
                let mount = try self.resolveMount(path)
                guard expected == nil || expected == mount.volume else { throw Failure("The registered APFS volume has changed.") }
                guard try GuestStorage.inspectDirectory(mount, requireEmpty: false) != nil else {
                    throw Failure("Missing Spooktacular directory. Prepare it for the service account with mode 700.")
                }
                return Response(message: "The service can read the dedicated folder.")
            }
        case .storage: return try await selectLibrary(request)
        case .images, .imageRemove, .prune, .diskUsage: return try await storageReport(request)
        case .templateList:
            return try catalog(templates)
        case .ps:
            return Response(machines: await inventory(records.values.sorted { $0.name < $1.name }))
        case .image:
            return Response(message: try await latest().lastPathComponent)
        default: break
        }
        guard Self.validName(name) else { throw Failure("Use a lowercase machine name starting with a letter, up to 63 characters.") }
        if request.command == .installCancel {
            guard let activeInstall, activeInstall.name == name, activeInstall.job.cancel() else {
                throw Failure("No cancellable installation for \(name).")
            }
            return Response(message: "Cancellation requested for \(name). Wait for create to finish cleanup before retrying.")
        }
        // Keep the destination and name reserved across storage awaits. Unrelated
        // library operations can proceed until a real installation starts.
        let reservesMount = [.createPlaced, .storageAttach, .storageMove].contains(request.command)
        if reservesMount {
            guard !placing else { throw Failure("Another storage placement is in progress.") }
            placing = true
        }
        defer { if reservesMount { placing = false } }
        if [.storageAttach, .create, .createPlaced].contains(request.command) {
            guard busy.insert(name).inserted else { throw Failure("\(name) is busy.") }
            defer { busy.remove(name) }
            if request.command == .storageAttach { return try await attach(request) }
            return try await create(request, image: image)
        }
        if request.command == .templateRemove {
            guard installing == nil else { throw Failure("Retry after installation finishes.") }
            guard request.force else { throw Failure("Confirm with --yes.") }
            try requireEntry(templates.appendingPathComponent(name))
            try discard(templates.appendingPathComponent(name))
            return Response(message: "Removed template \(name).")
        }
        guard var record = records[name] else { throw Failure("Unknown machine '\(name)'.") }
        if request.command == .inspect { return Response(machines: await inventory([record])) }
        guard busy.insert(name).inserted else { throw Failure("\(name) is busy.") }
        defer { busy.remove(name) }
        if request.command == .storageDetach { return try detach(request) }
        if let entry = placements[name], ![.stop, .pause, .resume].contains(request.command) {
            do { record = try await StorageIO.read { try self.current(entry) } }
            catch { throw Failure("Storage unavailable for \(name). Check \(entry.mount.url.path) and its registered identity. \(error.localizedDescription)") }
            guard !maintenance() else { throw Failure("Service maintenance in progress.") }
            records[name] = record
        }
        if request.command == .storageMove { return try await move(request, record: record) }
        switch request.command {
        case .templateCreate, .snapshotList, .snapshotCreate, .snapshotRemove, .snapshotRestore:
            return try await capture(request, machine: record)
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
        let history = history(name)
        if FileManager.default.fileExists(atPath: history.path) { try discard(history) }
        try discard(folder(name))
        if placements[name] != nil { try persist(name, nil) }
        records[name] = nil
        errors[name] = nil
    }

    private func stopped(_ name: String) throws {
        if live[name] != nil { activity.record(name, "runtime", "stopped") }
        starts[name] = nil
        releaseRuntime(name)
        if records[name]?.ephemeral == true { try removeMachine(name) }
    }

    private nonisolated func readRecord(_ url: URL) throws -> Machine {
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

    private func capture(_ request: Request, machine: Machine) async throws -> Response {
        let fm = FileManager.default
        let name = machine.name
        let history = history(name)
        if !fm.fileExists(atPath: history.path) {
            try fm.createDirectory(at: history, withIntermediateDirectories: placements[name] == nil, attributes: [.posixPermissions: 0o700])
        }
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
        let staged = (template ? root : placements[name]?.directory ?? root).appendingPathComponent(".capture-\(UUID())")
        defer { try? fm.removeItem(at: staged) }
        if request.command == .snapshotRestore {
            guard request.force else { throw Failure("Restore replaces the current disk. Confirm with --yes.") }
            if placements[name] != nil { try GuestStorage.validateFiles(target) }
            let restored = try readRecord(target)
            guard restored.name == name, restored.instanceID == machine.instanceID, restored.mac == machine.mac else {
                throw Failure("Snapshot belongs to another VM.")
            }
            if let entry = placements[name] {
                guard restored.subnet == machine.subnet, restored.guest == machine.guest,
                      try GuestStorage.validate(restored, folder: target) == entry.macIdentifier else {
                    throw Failure("Snapshot identity mismatch.")
                }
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
        if template && placements[name] != nil {
            try await GuestStorage.copy(folder(name), to: staged)
            try GuestStorage.validateFiles(staged)
            _ = try Disks.inspect(staged, count: machine.layers ?? 0)
        } else {
            try Disks.clone(folder(name), to: staged)
        }
        try fm.moveItem(at: staged, to: target)
        return Response(message: "Created \(template ? "template" : "snapshot") \(label).")
    }

    private func instantiate(_ request: Request, source: String, image: FileHandle?, parent: URL, mount: LibraryLocation?) async throws -> Response {
        guard Self.validName(source), image == nil, request.disk == nil else {
            throw Failure("Use a valid template name without an image or disk size.")
        }
        let template = templates.appendingPathComponent(source)
        try requireEntry(template)
        let base = try readRecord(template)
        guard base.firstBoot || request.account == nil else {
            throw Failure("A provisioned template inherits its existing account.")
        }
        let stage = parent.appendingPathComponent(".branch-\(UUID())")
        defer { try? FileManager.default.removeItem(at: stage) }
        if mount != nil {
            installing = base.guest
            defer { installing = nil }
            try await GuestStorage.copy(template, to: stage)
            try GuestStorage.validateFiles(stage)
        } else {
            try Disks.clone(template, to: stage)
        }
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
        try publish(child, stage: stage, mount: mount)
        let hint = child.guest == .macos && !child.firstBoot
            ? " This copy inherits credentials and SSH host keys. On a trusted network, run spook provision \(child.name) --rotate-host-keys after boot." : ""
        return Response(message: "Created \(child.name) from \(source)." + hint)
    }
}

// MARK: - Library administration

extension Manager {
    private func storageReport(_ request: Request) async throws -> Response {
        if request.command == .diskUsage {
            var items = try [machines, templates, snapshots, images, volumes].map {
                try LibraryStorage.measure(URL(fileURLWithPath: $0.path, isDirectory: true))
            }
            for (name, entry) in placements.sorted(by: { $0.key < $1.key }) {
                let measured = try? await StorageIO.read {
                    _ = try self.current(entry)
                    return try LibraryStorage.measure(entry.directory)
                }
                guard let item = measured else { continue }
                items.append(StorageItem(name: "storage/\(name)", logicalBytes: item.logicalBytes, allocatedBytes: item.allocatedBytes))
            }
            let note = placements.isEmpty ? "" : " Only accessible dedicated volumes are listed. Free space refers to the host library."
            return Response(message: "Shared APFS blocks can be counted more than once. Allocated size is not reclaimable space." + note,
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

    private func checkEmptyLibrary() throws {
        guard installing == nil, !fetching, live.isEmpty, busy.isEmpty, records.isEmpty else {
            throw Failure("Storage selection requires an empty, idle library. Existing guests are never moved.")
        }
        let fm = FileManager.default
        for directory in [images, templates, machines, snapshots, volumes] {
            guard try fm.contentsOfDirectory(atPath: directory.path).isEmpty else {
                throw Failure("Current storage contains files. Refusing to hide existing data.")
            }
        }
    }

    private func selectLibrary(_ request: Request) async throws -> Response {
        try checkEmptyLibrary()
        let fm = FileManager.default
        let marker = home.appendingPathComponent("storage.json")
        var selected: LibraryLocation?
        if let path = request.source {
            guard path.hasPrefix("/Volumes/"), !path.contains(".."), !path.contains("\n") else {
                throw Failure("Use an existing empty, private APFS folder under /Volumes/.")
            }
            selected = try await StorageIO.read {
                let candidate = try LibraryLocation.validated(URL(fileURLWithPath: path, isDirectory: true))
                guard try FileManager.default.contentsOfDirectory(atPath: path).isEmpty else {
                    throw Failure("Use an empty directory owned by the service account with mode 700.")
                }
                return candidate
            }
            try checkPlacement()
            try checkEmptyLibrary()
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
              !([root, home] + placements.values.map(\.directory)).contains(where: {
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

// MARK: - Dedicated guest volumes

extension Manager {
    private var registry: URL { home.appendingPathComponent("placements.json") }

    private func persist(_ name: String, _ placement: GuestStorage?) throws {
        var next = placements
        next[name] = placement
        try JSONEncoder().encode(next).write(to: registry, options: .atomic)
        placements = next
    }

    private nonisolated func checkMount(_ mount: LibraryLocation) throws {
        guard try resolveMount(mount.url.path).volume == mount.volume else {
            throw Failure("The registered APFS volume has changed.")
        }
    }

    private func destination(_ request: Request) async throws -> LibraryLocation {
        guard let path = request.storageMount else { throw Failure("Specify --storage /Volumes/NAME.") }
        let mount = try await StorageIO.read { try self.resolveMount(path) }
        try checkPlacement()
        guard !placements.values.contains(where: { $0.mount.volume == mount.volume || $0.mount.url.path == mount.url.path }),
              try root.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString != mount.volume,
              try home.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString != mount.volume else {
            throw Failure("Use a separate APFS volume for each guest, distinct from the host library.")
        }
        return mount
    }

    private func checkPlacement() throws {
        guard !maintenance(), installing == nil else {
            throw Failure("Service maintenance or installation in progress. Retry after it finishes.")
        }
    }

    private func prepare(_ mount: LibraryLocation, preview: Bool) async throws -> URL {
        let existing = try await StorageIO.read {
            try self.checkMount(mount)
            return try GuestStorage.inspectDirectory(mount, requireEmpty: true)
        }
        try checkPlacement()
        if let existing { return existing }
        guard !preview else {
            throw Failure("Storage access unverified. Prepare the Spooktacular folder with mode 700 and run spook doctor --storage \(mount.url.path).")
        }
        let directory = try await StorageIO.write {
            try self.checkMount(mount)
            let dir = mount.url.appendingPathComponent("Spooktacular", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            guard let created = try GuestStorage.inspectDirectory(mount, requireEmpty: true) else {
                throw Failure("The new storage folder disappeared.")
            }
            return created
        }
        try checkPlacement()
        return directory
    }

    private func history(_ name: String) -> URL {
        placements[name]?.history ?? snapshots.appendingPathComponent(name)
    }

    private nonisolated func current(_ entry: GuestStorage) throws -> Machine {
        try checkMount(entry.mount)
        try GuestStorage.privateDirectory(entry.directory, on: entry.mount)
        try GuestStorage.validateFiles(entry.folder)
        let record = try readRecord(entry.folder)
        guard record.name == entry.machine.name, record.instanceID == entry.machine.instanceID,
              record.mac == entry.machine.mac, record.subnet == entry.machine.subnet,
              record.guest == entry.machine.guest, record.ephemeral != true,
              try platformID(record, at: entry.folder) == entry.macIdentifier else {
            throw Failure("Guest identity changed. Check the mounted volume.")
        }
        if FileManager.default.fileExists(atPath: entry.history.path) {
            try GuestStorage.privateDirectory(entry.history, on: entry.mount)
        }
        return record
    }

    private nonisolated func platformID(_ machine: Machine, at folder: URL) throws -> Data? {
        guard machine.guest == .macos else { return nil }
        return try Data(contentsOf: Hardware(folder: folder).identifier)
    }

    private func publish(_ record: Machine, stage: URL, mount: LibraryLocation?) throws {
        if let mount {
            try checkMount(mount)
            let entry = GuestStorage(mount: mount, machine: record, macIdentifier: try platformID(record, at: stage))
            try FileManager.default.moveItem(at: stage, to: entry.folder)
            // A failed registry write leaves a complete, attachable guest on disk.
            try persist(record.name, entry)
        } else {
            try FileManager.default.moveItem(at: stage, to: folder(record.name))
        }
        records[record.name] = record
    }

    private nonisolated func validateHistory(_ directory: URL, record: Machine, id: Data?) throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            for label in try FileManager.default.contentsOfDirectory(atPath: directory.path) {
                guard Self.validName(label) else { throw Failure("Unexpected snapshot entry.") }
                let snap = directory.appendingPathComponent(label)
                try GuestStorage.validateFiles(snap)
                let saved = try readRecord(snap)
                guard saved.name == record.name, saved.instanceID == record.instanceID, saved.mac == record.mac,
                      saved.subnet == record.subnet, saved.guest == record.guest,
                      try GuestStorage.validate(saved, folder: snap) == id else { throw Failure("Snapshot identity mismatch.") }
            }
        }
    }

    private func attach(_ request: Request) async throws -> Response {
        let name = request.name
        guard records[name] == nil, installing == nil else { throw Failure("Name in use or installation in progress.") }
        let mount = try await destination(request)
        let entry = try await StorageIO.read { try self.readAttachment(mount, name: name) }
        try checkPlacement()
        return try register(request, entry: entry)
    }

    private nonisolated func readAttachment(_ mount: LibraryLocation, name: String) throws -> GuestStorage {
        let dir = mount.url.appendingPathComponent("Spooktacular", isDirectory: true)
        try GuestStorage.privateDirectory(dir, on: mount)
        let path = dir.appendingPathComponent("machine", isDirectory: true)
        try GuestStorage.validateFiles(path)
        let record = try readRecord(path)
        guard record.name == name else { throw Failure("The stored VM name does not match \(name).") }
        let id = try GuestStorage.validate(record, folder: path)
        let entry = GuestStorage(mount: mount, machine: record, macIdentifier: id)
        _ = try current(entry)
        try validateHistory(entry.history, record: record, id: id)
        return entry
    }

    private func register(_ request: Request, entry: GuestStorage) throws -> Response {
        let record = entry.machine
        let id = entry.macIdentifier
        try checkResources(record.cpus, record.memory)
        let name = record.name
        let mount = entry.mount
        for other in records.values {
            guard other.instanceID != record.instanceID, other.mac.lowercased() != record.mac.lowercased(),
                  other.subnet != record.subnet else { throw Failure("VM identity, MAC or subnet already registered.") }
            if let id, other.guest == .macos {
                let otherID = try placements[other.name]?.macIdentifier ?? platformID(other, at: folder(other.name))
                guard id != otherID else { throw Failure("Virtual Mac identity already registered.") }
            }
        }
        let parts = record.subnet.split(separator: ".")
        guard parts.count == 3, ["192.168", "172.30", "10.231"].contains(parts.prefix(2).joined(separator: ".")),
              let index = Int(parts[2]), (64...254).contains(index), String(index) == parts[2],
              record.subnet == parts.joined(separator: "."),
              !(try routes()).contains(where: { $0.intersects(record.subnet) }) else { throw Failure("Invalid or conflicting subnet.") }
        if request.dryRun == true { return Response(message: "Would attach \(name).") }
        try persist(name, entry)
        records[name] = record
        return Response(message: "Attached \(name) from \(mount.url.path).")
    }

    private func detach(_ request: Request) throws -> Response {
        let name = request.name
        guard placements[name] != nil, live[name] == nil else { throw Failure("Select a stopped VM on a dedicated volume.") }
        if request.dryRun == true { return Response(message: "Would detach \(name).") }
        guard request.force else { throw Failure("Confirm with --yes.") }
        try persist(name, nil)
        records[name] = nil
        errors[name] = nil
        return Response(message: "Detached \(name). Files and mount unchanged.")
    }
}

extension Manager {
    private func move(_ request: Request, record: Machine) async throws -> Response {
        let name = record.name
        let fm = FileManager.default
        guard placements[name] == nil, live[name] == nil, installing == nil, record.ephemeral != true else {
            throw Failure("Move requires a stopped persistent library VM and an idle installer.")
        }
        let mount = try await destination(request)
        let preview = request.dryRun == true
        guard preview || request.force else { throw Failure("Confirm with --yes.") }
        let source = folder(name)
        let oldHistory = history(name)
        let id = try GuestStorage.validate(record, folder: source)
        try validateHistory(oldHistory, record: record, id: id)
        let entry = GuestStorage(mount: mount, machine: record, macIdentifier: id)
        _ = try await prepare(mount, preview: preview)
        if preview { return Response(message: "Would move \(name) to \(mount.url.path). Folder readable. Write access unverified.") }
        installing = record.guest
        defer { installing = nil }
        let stage = entry.directory.appendingPathComponent(".copy-\(UUID())")
        defer { try? fm.removeItem(at: stage) }
        try await GuestStorage.copy(source, to: stage)
        try checkMount(mount)
        guard try GuestStorage.validate(record, folder: stage) == id else { throw Failure("Copied identity mismatch.") }
        let hasHistory = fm.fileExists(atPath: oldHistory.path)
        let stagedHistory = entry.directory.appendingPathComponent(".history-\(UUID())")
        defer { try? fm.removeItem(at: stagedHistory) }
        var copiedHistory = false
        var committed = false
        defer {
            if !committed && copiedHistory { try? fm.removeItem(at: entry.history) }
        }
        if hasHistory {
            try await GuestStorage.copy(oldHistory, to: stagedHistory)
            try checkMount(mount)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stagedHistory.path)
            try validateHistory(stagedHistory, record: record, id: id)
            try fm.moveItem(at: stagedHistory, to: entry.history)
            copiedHistory = true
        }
        try checkMount(mount)
        try fm.moveItem(at: stage, to: entry.folder)
        // Keep the old data until both registration and the same-volume rename succeed.
        let backup = machines.appendingPathComponent(".moved-\(name)-\(UUID())")
        let past = snapshots.appendingPathComponent(backup.lastPathComponent)
        do {
            try fm.moveItem(at: source, to: backup)
            do {
                if hasHistory { try fm.moveItem(at: oldHistory, to: past) }
                try persist(name, entry)
            } catch {
                if hasHistory { try? fm.moveItem(at: past, to: oldHistory) }
                try fm.moveItem(at: backup, to: source)
                throw error
            }
        } catch {
            try? fm.moveItem(at: entry.folder, to: stage)
            throw error
        }
        committed = true
        return Response(message: "Moved \(name) to \(mount.url.path). Retained original at \(backup.path)" +
                        (hasHistory ? " and \(past.path)" : "") + ". Verify the guest before removing the backup.")
    }
}
