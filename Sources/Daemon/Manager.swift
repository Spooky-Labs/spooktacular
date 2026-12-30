import Foundation
import Virtualization
import Security

/// Owns the VM library and coordinates runtime changes on the main actor.
///
/// Each active machine has a ``GuestRuntime``. The manager serializes mutations for each name while allowing inventory queries to observe progress. Only the daemon owns live virtualization objects.
@MainActor
final class Manager: NSObject, @preconcurrency VZVirtualMachineDelegate {
    /// Service directory containing the library selection and placement registry.
    let home: URL
    /// Durably registered dedicated volumes, keyed by VM name.
    private(set) var placements = [String: GuestStorage]()
    private var placing = false
    /// Validates mounted volume identity before access.
    let reader: GuestVolumeReader
    private var location: LibraryLocation?
    /// Currently selected library directory.
    var root: URL { location?.url ?? home }
    let activity: Activity
    /// Independent data disks in the selected library.
    var volumes: URL { root.appendingPathComponent("volumes") }
    /// Owner allowed to offer a read-only host directory.
    let operatorID: uid_t
    /// Restore image cache.
    var images: URL { root.appendingPathComponent("images") }
    /// VM directories on the library filesystem.
    var machines: URL { root.appendingPathComponent("machines") }
    /// Base disks and records used for cloning.
    var templates: URL { root.appendingPathComponent("templates") }
    /// Snapshot histories for library VMs.
    var snapshots: URL { root.appendingPathComponent("snapshots") }
    /// Registered machines, including stopped guests on unavailable volumes.
    private(set) var records = [String: Machine]()
    /// Sessions occupying capacity or holding disk attachments.
    private(set) var live = [String: GuestSession]()
    /// Build a runtime for validated hardware and a machine record.
    let makeGuest: @MainActor (Hardware, Machine) throws -> PreparedGuest
    private let fetchImage: (URL) async throws -> URL
    /// Host routes excluded from guest subnet allocation.
    let routes: () throws -> [Network.Route]
    /// Reports whether the package installer owns the maintenance gate.
    let maintenance: () -> Bool
    private var busy = Set<String>()
    private var imports = [String: Task<Response, Error>]()
    private var errors = [String: String]()
    /// Current installation, clone or migration. Only real installers have a cancellation job.
    private(set) var installing: (guest: Guest, name: String, job: InstallJob?)?
    /// Probe used by the installer to check free space.
    let checkSpace: @Sendable (URL) throws -> UInt64
    /// Whether an image download owns the cache.
    private(set) var fetching = false

    /// Stage only on an unpublished disk, with the creation reservation still held.
    var prepareUserData: @Sendable (URL, Int, String) async throws -> Void = GuestPreparation.stage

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
         makeGuest: @escaping @MainActor (Hardware, Machine) throws -> PreparedGuest = { try $0.makeVM($1) },
         fetchImage: @escaping (URL) async throws -> URL = Images.latest,
         routes: @escaping () throws -> [Network.Route] = Network.routes,
         resolveMount: @escaping @Sendable (String) throws -> LibraryLocation = GuestStorage.mounted,
         checkSpace: @escaping @Sendable (URL) throws -> UInt64 = LibraryStorage.available,
         maintenance: @escaping () -> Bool = { false }) throws {
        self.checkSpace = checkSpace
        self.reader = GuestVolumeReader(resolveMount: resolveMount)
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

    /// Locate a VM on its registered volume or in the library.
    func folder(_ name: String) -> URL { placements[name]?.folder ?? machines.appendingPathComponent(name) }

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
        let idle = (refreshed ?? machine).savedState == nil ? "stopped" : "suspended"
        return Status(machine: refreshed ?? machine, state: session?.state ?? (unavailable ? "unavailable" : idle),
                      lastError: unavailable ? "Check the registered storage volume for \(name)." : errors[name],
                      startedAt: session?.startedAt, storageMount: placement?.mount.url.path,
                      storageUUID: placement?.mount.volume,
                      networkState: machine.mode == .none ? "disabled" : session.map {
                          $0.networkDisconnected ? "disconnected" : ($0.startedAt == nil ? "starting" : "attached")
                      } ?? "inactive", traffic: session?.relay?.traffic,
                      saveRestoreConfigurationSupported: machine.guest == .macos ? session.map {
                          if case .success = $0.saveSupport { return true }
                          return false
                      } : nil)
    }

    /// Count active sessions and the macOS installer against the host limit.
    func checkCapacity(_ guest: Guest) throws {
        let count = live.keys.filter { records[$0]?.guest == .macos }.count
        if guest == .macos && count + (installing?.guest == .macos ? 1 : 0) >= 2 {
            throw Failure("Two macOS guests are already active. Stop one before starting or installing another.")
        }
    }

    /// Serialize downloads into the shared cache.
    func latest() async throws -> URL {
        guard !fetching else { throw Failure("An image download is already in progress.") }
        fetching = true
        defer { fetching = false }
        return try await fetchImage(images)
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
        guard request.protocolVersion == request.requiredVersion else {
            throw Failure("Unsupported XPC protocol version. Update the CLI and daemon together.")
        }
        if let spec = request.network {
            guard request.command.stagesGuestFiles || [.create, .createPlaced, .networkSet].contains(request.command) else {
                throw Failure("Use create or network set to change networking.")
            }
            try spec.validate()
        }
        if request.expectedInstance != nil {
            let cloning = request.command.stagesGuestFiles || [.create, .createPlaced].contains(request.command)
            guard cloning ? request.source != nil : [.run, .stop, .rm, .networkSet].contains(request.command) else {
                throw Failure("Invalid instance guard.")
            }
        }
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
            let canonical = URL(fileURLWithPath: path, isDirectory: true).path
            let expected = placements.values.first { $0.mount.url.path == canonical }?.mount.volume
            let inspection = try await StorageIO.read { [reader] in reader.inspect(path, expected: expected) }
            if let failure = inspection.failure, request.detailedStorage != true { throw Failure(failure) }
            return Response(message: inspection.failure ?? "The service can read the dedicated folder.",
                            storageInspection: inspection)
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
        // Use the same snapshot for the operator's preview and the installer's locked check.
        var blockers = [String]()
        for (name, session) in live.sorted(by: { $0.key < $1.key }) {
            let action = session.state == "paused" ? "Resume and shut down" : "Shut down"
            blockers.append("\(action) \(name) (\(session.state)).")
        }
        if let installing { blockers.append("Wait for installation of \(installing.name) to finish.") }
        if fetching { blockers.append("Wait for the image download to finish.") }
        for name in busy.sorted() where name != installing?.name {
            blockers.append("Wait for pending work on \(name) to finish.")
        }
        let idle = blockers.isEmpty
        if locked { blockers.append("Installer maintenance is in progress. Wait for it to finish.") }
        let task = SecTaskCreateFromSelf(nil)
        func enabled(_ key: String) -> Bool {
            guard let task else { return false }
            return SecTaskCopyValueForEntitlement(task, key as CFString, nil) as? Bool == true
        }
        let virtualization = enabled("com.apple.security.virtualization")
        let vmnet = enabled("com.apple.developer.networking.vmnet")
        let modes = ["none"] + (vmnet ? ["shared", "host-only", "private", "restricted", "dual"] : [])
        return Response(serviceVersion: spookVersion, message: """
        Service          spookd \(spookVersion) online
        Virtualization   \(virtualization ? "entitled" : "missing entitlement")
        vmnet            \(vmnet ? "entitled" : "missing entitlement")
        Networks         \(modes.joined(separator: ", "))
        Active machines  \(live.count)
        Storage          \(root.path)
        """ + (locked ? "\nMaintenance      " + (idle ? "ready" : "busy") : ""), volumeFree: try? LibraryStorage.available(root), storagePath: root.path,
            storageWritable: FileManager.default.isWritableFile(atPath: root.path),
            virtualizationEntitled: virtualization,
            vmnetEntitled: vmnet, networkModes: modes, canShareOperatorDirectory: operatorID == geteuid(), upgradeBlockers: blockers)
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
        // A local capture inherits the source VM's lineage. It must never
        // masquerade as an unchanged entry in the registry cache.
        if request.command == .templateCreate, request.source?.wholeMatch(of: #/oci-[0-9a-f]{48}/#) != nil {
            throw Failure("This template name is reserved for registry images.")
        }
        // Template and machine names are independent. Pin this catalog
        // entry across storage awaits without preventing unrelated boots.
        let templateKey = "template \(name)"
        if request.command == .templateImport {
            guard let digest = request.imageDigest, OCIDigest.valid(digest), name == OCIDigest.templateName(digest) else {
                throw Failure("Expected a template name derived from its full sha256 manifest digest.")
            }
            // Parallel launches of one digest can share a read or an import.
            // A writer following a cache miss must still stage its own file.
            while let pending = imports[digest] {
                let result = try await pending.value
                try Task.checkCancellation()
                if image == nil || !result.machines.isEmpty { return result }
            }
            let operation = Task {
                defer { imports[digest] = nil }
                try checkRegistryLibrary()
                return try await withReservation(templateKey) {
                    try await importTemplate(name: name, digest: digest, image: image)
                }
            }
            imports[digest] = operation
            return try await withTaskCancellationHandler {
                try await operation.value
            } onCancel: {
                operation.cancel()
            }
        }
        if request.command == .templateExport {
            return try await withReservation(templateKey) {
                try await exportTemplate(request, image: image)
            }
        }
        if request.command == .templateRemove {
            guard !busy.contains(templateKey) else { throw Failure("\(templateKey) is busy.") }
            guard installing == nil else { throw Failure("Retry after installation finishes.") }
            guard request.force else { throw Failure("Confirm with --yes.") }
            let template = templates.appendingPathComponent(name)
            try MachineFiles.requireEntry(template)
            try MachineFiles.discard(template)
            return Response(message: "Removed template \(name).")
        }
        guard let record = records[name] else { throw Failure("Unknown machine '\(name)'.") }
        if let expected = request.expectedInstance, record.instanceID != expected {
            throw Failure("VM instance changed. Check the current UUID.")
        }
        if request.command == .inspect {
            let machines = await inventory([record])
            return Response(machines: machines)
        }
        return try await withReservation(name) {
            try await operate(request, machine: record)
        }
    }

    /// A long transfer can outlive the mount or the start of installer maintenance.
    func checkRegistryLibrary() throws {
        guard !maintenance() else { throw Failure("Service maintenance in progress.") }
        try location?.check()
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
        if let state = machine.savedState {
            if live[name] != nil && request.command == .stop && request.force {
                return try await control(request, record: machine)
            }
            guard live[name] == nil, placements[name] == nil, root == home else {
                throw Failure("Restore requires the original local library and an inactive VM.")
            }
            switch request.command {
            case .resume: return try await start(Request(command: .resume, name: name), record: machine)
            case .discardState:
                try consumeState(state, of: machine)
                return Response(message: "Discarded saved memory for \(name).")
            default: throw Failure("Resume \(name) or discard saved memory with spook suspend \(name) --discard first.")
            }
        }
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
        case .networkSet:
            return try changeNetwork(request, record: record)
        case .diskInspect:
            guard live[name] == nil else { throw Failure("Stop the machine before inspecting its disk.") }
            return Response(disks: try Disks.inspect(folder(name), count: record.layers ?? 0))
        case .run:
            return try await start(request, record: record)
        case .rm:
            guard live[name] == nil, request.force else { throw Failure("Stop the machine and confirm removal first.") }
            try removeMachine(name)
            return Response(message: "Removed \(name).")
        case .pause, .resume, .suspend, .stop:
            return try await control(request, record: record)
        default: throw Failure("Unsupported command.")
        }
    }

    /// Hold the global installation slot across suspension, including cleanup after cancellation.
    func withInstallation(_ guest: Guest, name: String, job: InstallJob? = nil,
                          work: () async throws -> Response) async throws -> Response {
        guard installing == nil else { throw Failure("Another installation is in progress.") }
        installing = (guest, name, job)
        defer { installing = nil }
        return try await work()
    }

    /// Make the guest and its volumes visible before boot can suspend.
    func activate(_ session: GuestSession, for name: String) {
        live[name] = session
        errors[name] = nil
    }

    /// Preserve a newer session or a runtime that is still stopping after a failed start.
    func releaseFailedStart(_ session: GuestSession, for name: String) {
        guard live[name] === session else { return }
        let state = session.runtime.state
        if state == .stopped || state == .error { live[name] = nil }
    }

    /// Publish a saved or restored record and discard any error from its previous disk.
    func remember(_ machine: Machine) {
        records[machine.name] = machine
        errors[machine.name] = nil
    }

    /// Forget a stopped machine only after its on-disk registration has been removed.
    func forget(_ name: String) {
        records[name] = nil
        errors[name] = nil
    }

    // MARK: - Virtual machine delegate

    func virtualMachine(_ virtualMachine: VZVirtualMachine, networkDevice: VZNetworkDevice,
                        attachmentWasDisconnectedWithError error: any Error) {
        guard let (name, session) = live.first(where: { $0.value.runtime === virtualMachine }) else { return }
        session.networkDisconnected = true
        errors[name] = "Network attachment disconnected. Check the host network before restarting."
        activity.record(name, "network", "disconnected")
        guard let record = records[name], record.mode != .none,
              let adapterIndex = virtualMachine.networkDevices.firstIndex(where: { $0 === networkDevice }),
              session.reconnectAttempts[adapterIndex, default: 0] < 3 else { return }
        let attempt = session.reconnectAttempts[adapterIndex, default: 0] + 1
        session.reconnectAttempts[adapterIndex] = attempt
        Task { @MainActor [weak self, weak session, weak networkDevice] in
            try? await Task.sleep(for: .seconds(1 << (attempt - 1)))
            guard let self, let session, self.live[name] === session, session.reconnectAttempts[adapterIndex] == attempt,
                  let networkDevice, session.runtime.state == .running, networkDevice.attachment == nil else { return }
            do {
                let adapter = try Network.adapter(adapterIndex, of: record)
                let devices = try Network.devices(for: adapter, group: session.networkGroup, relay: session.relay)
                guard let replacement = devices.first?.attachment else { return }
                networkDevice.attachment = replacement
                guard let vm = session.runtime as? VZVirtualMachine, vm.networkDevices.allSatisfy({ $0.attachment != nil }),
                      session.reconnectAttempts[adapterIndex] == attempt else { return }
                session.networkDisconnected = false
                if self.errors[name]?.hasPrefix("Network attachment disconnected.") == true { self.errors[name] = nil }
                self.activity.record(name, "network", "reattached")
            } catch {
                self.errors[name] = "Network attachment disconnected. " + error.localizedDescription
            }
        }
    }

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
        runtimeFailed(virtualMachine, error: error)
    }

    /// The async operation and the delegate can observe a terminal error in either order.
    func runtimeFailed(_ runtime: any GuestRuntime, error: Error) {
        if let name = live.first(where: { $0.value.runtime === runtime })?.key {
            activity.record(name, "runtime", "failed")
            errors[name] = error.localizedDescription
            live[name] = nil
        }
    }

    private func removeMachine(_ name: String) throws {
        let history = history(name)
        if FileManager.default.fileExists(atPath: history.path) { try MachineFiles.discard(history) }
        try MachineFiles.discard(folder(name))
        if placements[name] != nil { try persist(name, nil) }
        forget(name)
    }

    /// Release the runtime and clean up any ephemeral disk.
    func stopped(_ name: String) throws {
        if live[name] != nil { activity.record(name, "runtime", "stopped") }
        live[name] = nil
        if records[name]?.ephemeral == true { try removeMachine(name) }
    }

    private var registry: URL { home.appendingPathComponent("placements.json") }

    /// Commit a placement change on disk before updating the in-memory registry.
    func persist(_ name: String, _ placement: GuestStorage?) throws {
        var next = placements
        next[name] = placement
        try JSONEncoder().encode(next).write(to: registry, options: .atomic)
        placements = next
    }

    /// Reject a library switch that would hide files or interrupt an operation.
    func checkEmptyLibrary() throws {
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

    /// Commit the selected library only after its directories have been prepared.
    func commitLibrary(_ selected: LibraryLocation?) throws {
        let marker = home.appendingPathComponent("storage.json")
        if let selected { try JSONEncoder().encode(selected).write(to: marker, options: .atomic) }
        else if location != nil { try FileManager.default.removeItem(at: marker) }
        location = selected
    }
}
