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
    private let reader: GuestVolumeReader
    private var location: LibraryLocation?
    private var root: URL { location?.url ?? home }
    private let activity: Activity
    private var volumes: URL { root.appendingPathComponent("volumes") }
    private let operatorID: uid_t
    private var images: URL { root.appendingPathComponent("images") }
    private var machines: URL { root.appendingPathComponent("machines") }
    private var templates: URL { root.appendingPathComponent("templates") }
    private var snapshots: URL { root.appendingPathComponent("snapshots") }
    private var records = [String: Machine]()
    private var live = [String: GuestSession]()
    private let makeGuest: (Hardware, Machine) throws -> any GuestRuntime
    private let fetchImage: (URL) async throws -> URL
    private let routes: () throws -> [Network.Route]
    private let readGreeting: (String, ContinuousClock.Instant) async throws -> Void
    private let maintenance: () -> Bool
    private var busy = Set<String>()
    private var errors = [String: String]()
    // Cloning and migration reserve the same slot but have no cancellable installer.
    private var installing: (guest: Guest, name: String, job: InstallJob?)?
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
    ///   - readGreeting: Read a bounded SSH identification line from a reserved guest address.
    ///   - maintenance: A check for operations restricted during installer maintenance.
    /// - Throws: An error if the service cannot validate or open its storage.
    init(root: URL, operatorID: uid_t = geteuid(),
         makeGuest: @escaping (Hardware, Machine) throws -> any GuestRuntime = { try $0.makeVM($1) },
         fetchImage: @escaping (URL) async throws -> URL = Images.latest,
         routes: @escaping () throws -> [Network.Route] = Network.routes,
         resolveMount: @escaping @Sendable (String) throws -> LibraryLocation = GuestStorage.mounted,
         checkSpace: @escaping @Sendable (URL) throws -> UInt64 = LibraryStorage.available,
         readGreeting: @escaping (String, ContinuousClock.Instant) async throws -> Void = probeSSHAsync,
         maintenance: @escaping () -> Bool = { false }) throws {
        self.checkSpace = checkSpace
        self.reader = GuestVolumeReader(resolveMount: resolveMount)
        self.makeGuest = makeGuest
        self.fetchImage = fetchImage
        self.routes = routes
        self.readGreeting = readGreeting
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
            let record = try MachineFiles.readRecord(folder)
            guard record.name == folder.lastPathComponent, validIdentifier(record.name) else {
                throw Failure("Invalid machine record in \(folder.path)")
            }
            records[record.name] = record
        }
        if fm.fileExists(atPath: registry.path) {
            placements = try JSONDecoder().decode([String: GuestStorage].self, from: Data(contentsOf: registry))
            for (name, entry) in placements {
                guard validIdentifier(name), name == entry.machine.name, records[name] == nil else {
                    throw Failure("Conflicting VM registration.")
                }
                records[name] = entry.machine
            }
        }
    }

    // MARK: - Machine records and capacity

    private func folder(_ name: String) -> URL { placements[name]?.folder ?? machines.appendingPathComponent(name) }

    private func inventory(_ selected: [Machine]) async -> [Status] {
        let entries = placements
        return await withTaskGroup(of: (String, Machine?).self) { group in
            for machine in selected {
                if let entry = entries[machine.name] {
                    group.addTask { [reader] in
                        let refreshed = try? await StorageIO.read(timeout: .seconds(2)) { try reader.current(entry) }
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
        let session = live[name]
        let placement = placements[name]
        let unavailable = placement != nil && refreshed == nil
        return Status(machine: refreshed ?? machine, state: session?.state ?? (unavailable ? "unavailable" : "stopped"),
                      lastError: unavailable ? "Check the registered storage volume for \(name)." : errors[name],
                      startedAt: session?.startedAt, storageMount: placement?.mount.url.path,
                      storageUUID: placement?.mount.volume)
    }

    private func checkCapacity(_ guest: Guest) throws {
        let count = live.keys.filter { records[$0]?.guest == .macos }.count
        if guest == .macos && count + (installing?.guest == .macos ? 1 : 0) >= 2 {
            throw Failure("Two macOS guests are already active. Stop one before starting or installing another.")
        }
    }

    // MARK: - Image retrieval and VM creation

    private func allocateSubnet() throws -> String {
        let destinations = try routes()
        return try Network.allocate(excluding: Set(records.values.map(\.subnet)), destinations: destinations)
    }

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
        guard validIdentifier(request.user) else { throw Failure("Invalid guest username.") }
        if request.command == .createOfflineKeys || request.account?.offlineKeys == true {
            guard request.command == .createOfflineKeys, let account = request.account,
                  account.offlineKeys == true, account.remoteLogin, account.keys.isEmpty else {
                throw Failure("Offline keys require pre-boot staging with Remote Login.")
            }
        }
        if let account = request.account {
            guard request.guest == .macos, account.remoteLogin || account.keys.isEmpty,
                  account.fullName.map({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.contains("\0") }) ?? true
            else { throw Failure("Check macOS account options. SSH keys require Remote Login.") }
        }
        try Hardware.checkResources(request.cpus, request.memory)
        let mount: LibraryLocation?
        let parent: URL
        if request.command.stagesGuestFiles && request.guest != .macos {
            throw Failure("Guest file staging requires macOS.")
        }
        if request.command == .createPlaced || (request.command.stagesGuestFiles && request.storageMount != nil) {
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
        var paths = [parent]
        if request.guest == .macos && image == nil {
            paths += [images, FileManager.default.temporaryDirectory]
        }
        let job = InstallJob(paths: paths, available: checkSpace)
        installing = (request.guest, name, job)
        defer { installing = nil }
        return try await job.run {
            try await self.install(request, image: image, parent: parent, mount: mount)
        }
    }

    /// Stage only on an unpublished disk, with the creation reservation still held.
    var prepareUserData: @Sendable (URL, Int, String) async throws -> Void = GuestPreparation.stage

    private func install(_ request: Request, image: FileHandle?, parent: URL, mount: LibraryLocation?) async throws -> Response {
        let name = request.name
        Activity.current?(JobProgress(stage: "Preparing VM storage"))
        let stage = parent.appendingPathComponent(".install-\(UUID().uuidString)")
        let fm = FileManager.default
        try fm.createDirectory(at: stage, withIntermediateDirectories: false)
        var keepAttachedDisk = false
        defer { if !keepAttachedDisk { try? fm.removeItem(at: stage) } }
        let hardware = Hardware(folder: stage)
        let (cpu, memory, disk, restore) = try await hardware.prepareInstallation(request, image: image, latest: latest)
        let record = Machine(name: name, guest: request.guest, user: request.user, cpus: cpu,
                             memory: memory, disk: disk, mac: VZMACAddress.randomLocallyAdministered().string,
                             subnet: try allocateSubnet(),
                             firstBoot: request.guest == .macos, account: request.account, ephemeral: request.ephemeral, instanceID: UUID())
        Activity.current?(JobProgress(stage: "Reserving private network"))
        do {
            let vm = try makeGuest(hardware, record)
            if let restore {
                Activity.current?(JobProgress(stage: "Installing macOS"))
                try await vm.install(from: restore)
                if image != nil { try fm.removeItem(at: restore) }
            }
        }
        if request.command.stagesGuestFiles {
            do { try await prepareUserData(stage, 0, record.user) }
            catch let error as GuestPreparation.AttachedDisk { keepAttachedDisk = true; throw error }
        }
        // Publication is synchronous on the VM actor after this final cancellation point.
        try Task.checkCancellation()
        try MachineFiles.save(record, to: stage)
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
        case .info, .ps, .inspect, .sshGreeting, .storageCheck, .templateList, .snapshotList, .images, .diskUsage:
            return try await dispatch(request, image: image)
        default:
            if request.dryRun == true {
                guard [.prune, .storage, .storageMove, .storageAttach, .storageDetach].contains(request.command) else { throw Failure("Unsupported preview.") }
                return try await dispatch(request, image: image)
            }
            return try await activity.perform(request) { try await dispatch(request, image: image) }
        }
    }

    private func dispatch(_ request: Request, image: FileHandle?) async throws -> Response {
        // The root-owned installer holds this gate from before its status
        // request until launchd has removed the job. Check on the same actor
        // as VM creation so a concurrent start cannot slip past an idle check.
        let locked = maintenance()
        if locked && ![.info, .ps, .inspect].contains(request.command) {
            throw Failure("Service maintenance in progress. Retry after installation finishes.")
        }
        switch request.command {
        case .info:
            return serviceInfo(locked: locked)
        case .volumeCreate, .volumeList, .volumeRemove: return try volume(request)
        case .storageCheck:
            guard let path = request.storageMount else { throw Failure("Specify --storage /Volumes/NAME.") }
            let expected = placements.values.first { $0.mount.url.path == path }?.mount.volume
            try await StorageIO.read { [reader] in try reader.checkAccess(path, expected: expected) }
            return Response(message: "The service can read the dedicated folder.")
        case .storage: return try await selectLibrary(request)
        case .images, .imageRemove, .prune, .diskUsage: return try await storageReport(request)
        case .templateList:
            return try MachineFiles.catalog(templates)
        case .ps:
            return Response(machines: await inventory(records.values.sorted { $0.name < $1.name }))
        case .image:
            return Response(message: try await latest().lastPathComponent)
        default: return try await dispatchNamed(request, image: image)
        }
    }

    private func serviceInfo(locked: Bool) -> Response {
        let idle = live.isEmpty && busy.isEmpty && installing == nil && !fetching
        let task = SecTaskCreateFromSelf(nil)
        func enabled(_ key: String) -> Bool {
            guard let task else { return false }
            return SecTaskCopyValueForEntitlement(task, key as CFString, nil) as? Bool == true
        }
        let virtualization = enabled("com.apple.security.virtualization")
        let vmnet = enabled("com.apple.developer.networking.vmnet")
        return Response(message: """
        Service          spookd \(spookVersion) online
        Virtualization   \(virtualization ? "entitled" : "missing entitlement")
        vmnet            \(vmnet ? "entitled" : "missing entitlement")
        Active machines  \(live.count)
        Storage          \(root.path)
        """ + (locked ? "\nMaintenance      " + (idle ? "ready" : "busy") : ""), volumeFree: try? LibraryStorage.available(root), storagePath: root.path,
            storageWritable: FileManager.default.isWritableFile(atPath: root.path),
            virtualizationEntitled: virtualization,
            vmnetEntitled: vmnet)
    }

    private func dispatchNamed(_ request: Request, image: FileHandle?) async throws -> Response {
        let name = request.name
        guard validIdentifier(name) else { throw Failure("Use a lowercase machine name starting with a letter, up to 63 characters.") }
        if request.command == .installCancel {
            guard let installing, installing.name == name, let job = installing.job, job.cancel() else {
                throw Failure("No cancellable installation for \(name).")
            }
            return Response(message: "Cancellation requested for \(name). Wait for create to finish cleanup before retrying.")
        }
        // Keep the destination and name reserved across storage awaits. Unrelated
        // library operations can proceed until a real installation starts.
        let reservesMount = request.command.stagesGuestFiles || [.createPlaced, .storageAttach, .storageMove].contains(request.command)
        if reservesMount {
            guard !placing else { throw Failure("Another storage placement is in progress.") }
            placing = true
        }
        defer { if reservesMount { placing = false } }
        if request.command.stagesGuestFiles || [.storageAttach, .create, .createPlaced].contains(request.command) {
            return try await withReservation(name) {
                if request.command == .storageAttach { return try await attach(request) }
                return try await create(request, image: image)
            }
        }
        if request.command == .templateRemove {
            guard installing == nil else { throw Failure("Retry after installation finishes.") }
            guard request.force else { throw Failure("Confirm with --yes.") }
            let template = templates.appendingPathComponent(name)
            try MachineFiles.requireEntry(template)
            try MachineFiles.discard(template)
            return Response(message: "Removed template \(name).")
        }
        guard let record = records[name] else { throw Failure("Unknown machine '\(name)'.") }
        if request.command == .sshGreeting { return try await greeting(request, machine: record) }
        if request.command == .inspect {
            let machines = await inventory([record])
            return Response(machines: machines, bootID: live[name]?.bootID)
        }
        return try await withReservation(name) {
            try await operate(request, machine: record)
        }
    }

    // Read-only. Never reserve the VM while waiting for the guest, so stop and pause can proceed.
    private func greeting(_ request: Request, machine: Machine) async throws -> Response {
        guard let options = request.greeting, (1...10_000).contains(options.milliseconds),
              options.hostAlias == machine.hostAlias, Network.validSubnet(machine.subnet) else {
            throw Failure("Invalid SSH readiness request or changed VM identity. Check spook inspect \(machine.name).")
        }
        guard machine.account?.remoteLogin != false else { throw Failure("Remote Login is disabled.") }
        // A pending probe must not keep a stopped VM or its vmnet attachment alive.
        guard let bootID = live[machine.name]?.bootID else { throw Failure("Start the guest first.") }
        func validate() throws {
            guard let session = live[machine.name], session.bootID == bootID, session.state == "running" else {
                throw Failure("The guest stopped or changed while waiting for SSH.")
            }
        }
        let deadline = ContinuousClock.now + .milliseconds(options.milliseconds)
        var issue: SSHProbeIssue? = .connection
        while ContinuousClock.now < deadline {
            try Task.checkCancellation()
            try validate()
            do {
                try await readGreeting(machine.ip, deadline)
                issue = nil
                break
            } catch let failure as SSHProbeIssue {
                issue = failure
                if failure == .denied { break }
                try await Task.sleep(until: min(deadline, .now + .seconds(2)), clock: .continuous)
            }
        }
        try Task.checkCancellation()
        try validate()
        return Response(greeting: GreetingResponse(hostAlias: machine.hostAlias, address: machine.ip, issue: issue), bootID: bootID)
    }

    // This reservation spans every suspension, including failed or cancelled storage checks.
    private func withReservation(_ name: String, work: () async throws -> Response) async throws -> Response {
        guard busy.insert(name).inserted else { throw Failure("\(name) is busy.") }
        defer { busy.remove(name) }
        return try await work()
    }

    private func operate(_ request: Request, machine: Machine) async throws -> Response {
        let name = machine.name
        var record = machine
        if request.command == .storageDetach { return try detach(request) }
        if let entry = placements[name], ![.stop, .pause, .resume].contains(request.command) {
            do { record = try await StorageIO.read { [reader] in try reader.current(entry) } }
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
            return try await start(request, record: record)
        case .rm:
            guard live[name] == nil, request.force else { throw Failure("Stop the machine and confirm removal first.") }
            try removeMachine(name)
            return Response(message: "Removed \(name).")
        case .pause, .resume, .stop:
            return try await control(request, record: record)
        default: throw Failure("Unsupported command.")
        }
    }

    // MARK: - Runtime lifecycle

    private func start(_ request: Request, record: Machine) async throws -> Response {
        let name = record.name
        guard live[name] == nil else { throw Failure("\(name) is already active.") }
        try checkCapacity(record.guest)
        try Hardware.checkResources(record.cpus, record.memory)
        let names = request.volumes ?? []
        guard Set(names).count == names.count else { throw Failure("Repeated data volume.") }
        let disks = try names.map { try availableVolume($0) }
        let share = try request.share.map(installationDirectory)
        let vm = try makeGuest(Hardware(folder: folder(name), dataDisks: disks, share: share), record)
        // Reserve capacity and volumes together before boot can suspend.
        let session = GuestSession(runtime: vm, volumes: names)
        live[name] = session
        errors[name] = nil
        do {
            try await session.boot(record, password: request.password, delegate: self)
            // A delegate callback can finish the VM while boot is suspended.
            guard live[name] === session else { throw Failure("\(name) stopped during startup.") }
            if record.firstBoot {
                var provisioned = record
                provisioned.firstBoot = false
                try MachineFiles.save(provisioned, to: folder(name))
                records[name] = provisioned
            }
        } catch {
            if live[name] === session, vm.state == .stopped || vm.state == .error { live[name] = nil }
            throw error
        }
        session.startedAt = Date()
        let hint = record.account?.remoteLogin == false ? " Remote Login disabled." : " SSH may take a few minutes."
        return Response(message: "Started \(name) (\(record.ip))." + hint, bootID: session.bootID)
    }

    private func control(_ request: Request, record: Machine) async throws -> Response {
        let name = record.name
        guard let session = live[name] else { throw Failure("\(name) is stopped.") }
        let vm = session.runtime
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
            if live[name] === session { try stopped(name) }
            return Response(message: record.ephemeral == true ? "Removed \(name)." : "Stopped \(name).")
        }
        guard vm.canRequestStop else {
            if vm.state == .paused { throw Failure("Resume \(name) before requesting shutdown.") }
            throw Failure("Cannot request shutdown of \(name) in its current state.")
        }
        try vm.requestStop()
        let hint = record.guest == .macos ? " macOS may ask for confirmation in the guest." : ""
        return Response(message: "Requested shutdown of \(name)." + hint)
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
        if let name = live.first(where: { $0.value.runtime === runtime })?.key {
            do { try stopped(name) } catch { errors[name] = error.localizedDescription }
        }
    }

    /// Records an abnormal stop and releases the runtime while preserving the machine for diagnosis.
    func virtualMachine(_ virtualMachine: VZVirtualMachine, didStopWithError error: Error) {
        if let name = live.first(where: { $0.value.runtime === virtualMachine })?.key {
            activity.record(name, "runtime", "failed")
            errors[name] = error.localizedDescription
            live[name] = nil
        }
    }
}

// MARK: - Storage and cleanup

extension Manager {
    private func removeMachine(_ name: String) throws {
        let history = history(name)
        if FileManager.default.fileExists(atPath: history.path) { try MachineFiles.discard(history) }
        try MachineFiles.discard(folder(name))
        if placements[name] != nil { try persist(name, nil) }
        records[name] = nil
        errors[name] = nil
    }

    private func stopped(_ name: String) throws {
        if live[name] != nil { activity.record(name, "runtime", "stopped") }
        live[name] = nil
        if records[name]?.ephemeral == true { try removeMachine(name) }
    }

    // MARK: - Snapshots and templates

    private func capture(_ request: Request, machine: Machine) async throws -> Response {
        let fm = FileManager.default
        let name = machine.name
        let history = history(name)
        if !fm.fileExists(atPath: history.path) {
            try fm.createDirectory(at: history, withIntermediateDirectories: placements[name] == nil, attributes: [.posixPermissions: 0o700])
        }
        if request.command == .snapshotList { return try MachineFiles.catalog(history) }
        guard let label = request.source, validIdentifier(label) else { throw Failure("Invalid template or snapshot name.") }
        let template = request.command == .templateCreate
        if template && machine.account?.offlineKeys == true {
            throw Failure("Create a template before adding offline keys. Otherwise every clone inherits access.")
        }
        let target = (template ? templates : history).appendingPathComponent(label)
        if request.command == .snapshotRemove || request.command == .snapshotRestore { try MachineFiles.requireEntry(target, snapshotOf: name) }
        if request.command == .snapshotRemove {
            guard request.force else { throw Failure("Confirm with --yes.") }
            try MachineFiles.discard(target)
            return Response(message: "Removed snapshot \(label).")
        }
        guard live[name] == nil else { throw Failure("Shut down \(name) before capturing or restoring it.") }
        let staged = (template ? root : placements[name]?.directory ?? root).appendingPathComponent(".capture-\(UUID())")
        defer { try? fm.removeItem(at: staged) }
        if request.command == .snapshotRestore {
            guard request.force else { throw Failure("Restore replaces the current disk. Confirm with --yes.") }
            records[name] = try MachineFiles.restore(target, machine: machine, placement: placements[name],
                                                     staged: staged, destination: folder(name))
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
        guard validIdentifier(source), image == nil, request.disk == nil else {
            throw Failure("Use a valid template name without an image or disk size.")
        }
        let template = templates.appendingPathComponent(source)
        try MachineFiles.requireEntry(template)
        let base = try MachineFiles.readRecord(template)
        let stagingFiles = request.command.stagesGuestFiles
        if stagingFiles && (base.guest != .macos || !base.firstBoot) {
            throw Failure("Guest file staging requires a macOS template captured before its first boot.")
        }
        guard base.firstBoot || request.account == nil else {
            throw Failure("A provisioned template inherits its existing account.")
        }
        let stage = parent.appendingPathComponent(".branch-\(UUID())")
        var keepAttachedDisk = false
        defer { if !keepAttachedDisk { try? FileManager.default.removeItem(at: stage) } }
        let reserved = mount != nil || stagingFiles
        if reserved { installing = (base.guest, request.name, nil) }
        defer { if reserved { installing = nil } }
        if mount != nil {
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
        let child = Machine(name: request.name, guest: base.guest,
                            user: base.firstBoot && request.account != nil ? request.user : base.user,
                            cpus: request.cpus ?? base.cpus, memory: request.memory ?? base.memory, disk: base.disk,
                            mac: VZMACAddress.randomLocallyAdministered().string,
                            subnet: try allocateSubnet(),
                            firstBoot: base.firstBoot, account: request.account ?? base.account,
                            layers: count + 1, template: source, ephemeral: request.ephemeral,
                            templateInstanceID: base.firstBoot ? nil : base.instanceID, instanceID: UUID())
        if stagingFiles {
            do { try await prepareUserData(stage, count + 1, child.user) }
            catch let error as GuestPreparation.AttachedDisk { keepAttachedDisk = true; throw error }
            try Task.checkCancellation()
        }
        _ = try makeGuest(hardware, child)
        try MachineFiles.save(child, to: stage)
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
                let measured = try? await StorageIO.read { [reader] in
                    _ = try reader.current(entry)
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
        live.first { $0.value.volumes.contains(name) }?.key
    }

    private func availableVolume(_ name: String) throws -> URL {
        guard validIdentifier(name) else { throw Failure("Invalid volume name.") }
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
        guard validIdentifier(name) else { throw Failure("Invalid volume name.") }
        if request.command == .volumeRemove {
            guard request.force else { throw Failure("Confirm removal with --yes.") }
            try MachineFiles.discard(availableVolume(name))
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

    private func destination(_ request: Request) async throws -> LibraryLocation {
        guard let path = request.storageMount else { throw Failure("Specify --storage /Volumes/NAME.") }
        let mount = try await StorageIO.read { [reader] in try reader.resolveMount(path) }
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
        let existing = try await StorageIO.read { [reader] in
            try reader.checkMount(mount)
            return try GuestStorage.inspectDirectory(mount, requireEmpty: true)
        }
        try checkPlacement()
        if let existing { return existing }
        guard !preview else {
            throw Failure("Storage access unverified. Prepare the Spooktacular folder with mode 700 and run spook doctor --storage \(mount.url.path).")
        }
        let directory = try await StorageIO.write { [reader] in
            try reader.checkMount(mount)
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

    private func publish(_ record: Machine, stage: URL, mount: LibraryLocation?) throws {
        if let mount {
            try reader.checkMount(mount)
            let entry = GuestStorage(mount: mount, machine: record, macIdentifier: try MachineFiles.platformID(record, at: stage))
            try FileManager.default.moveItem(at: stage, to: entry.folder)
            // A failed registry write leaves a complete, attachable guest on disk.
            try persist(record.name, entry)
        } else {
            try FileManager.default.moveItem(at: stage, to: folder(record.name))
        }
        records[record.name] = record
    }

    private func attach(_ request: Request) async throws -> Response {
        let name = request.name
        guard records[name] == nil, installing == nil else { throw Failure("Name in use or installation in progress.") }
        let mount = try await destination(request)
        let entry = try await StorageIO.read { [reader] in try reader.readAttachment(mount, name: name) }
        try checkPlacement()
        return try register(request, entry: entry)
    }

    private func register(_ request: Request, entry: GuestStorage) throws -> Response {
        let record = entry.machine
        let id = entry.macIdentifier
        try Hardware.checkResources(record.cpus, record.memory)
        let name = record.name
        let mount = entry.mount
        for other in records.values {
            guard other.instanceID != record.instanceID, other.mac.lowercased() != record.mac.lowercased(),
                  other.subnet != record.subnet else { throw Failure("VM identity, MAC or subnet already registered.") }
            if let id, other.guest == .macos {
                let otherID = try placements[other.name]?.macIdentifier ?? MachineFiles.platformID(other, at: folder(other.name))
                guard id != otherID else { throw Failure("Virtual Mac identity already registered.") }
            }
        }
        guard Network.validSubnet(record.subnet),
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
        guard placements[name] == nil, live[name] == nil, installing == nil, record.ephemeral != true else {
            throw Failure("Move requires a stopped persistent library VM and an idle installer.")
        }
        let mount = try await destination(request)
        let preview = request.dryRun == true
        guard preview || request.force else { throw Failure("Confirm with --yes.") }
        let source = folder(name)
        let oldHistory = history(name)
        let id = try GuestStorage.validate(record, folder: source)
        try MachineFiles.validateHistory(oldHistory, record: record, id: id)
        let entry = GuestStorage(mount: mount, machine: record, macIdentifier: id)
        _ = try await prepare(mount, preview: preview)
        if preview { return Response(message: "Would move \(name) to \(mount.url.path). Folder readable. Write access unverified.") }
        installing = (record.guest, name, nil)
        defer { installing = nil }
        return try await entry.migrate(from: source, snapshots: oldHistory, reader: reader) {
            try persist(name, entry)
        }
    }
}
