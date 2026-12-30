import Foundation

extension Manager {
    /// Resolve a dedicated APFS mount distinct from the library and existing placements.
    func destination(_ request: Request) async throws -> LibraryLocation {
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

    /// Recheck maintenance and installation gates after asynchronous volume access.
    func checkPlacement() throws {
        guard !maintenance(), installing == nil else {
            throw Failure("Service maintenance or installation in progress. Retry after it finishes.")
        }
    }

    /// Require an empty directory and never create it during a preview.
    func prepare(_ mount: LibraryLocation, preview: Bool) async throws -> URL {
        let existing = try await StorageIO.read { [reader] in
            try reader.checkMount(mount)
            return try GuestStorage.emptyDirectory(mount)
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
            guard let created = try GuestStorage.emptyDirectory(mount) else {
                throw Failure("The new storage folder disappeared.")
            }
            return created
        }
        try checkPlacement()
        return directory
    }

    /// Resolve the snapshot history for a registered VM.
    func history(_ name: String) -> URL {
        placements[name]?.history ?? snapshots.appendingPathComponent(name)
    }

    /// Move a complete staged VM into place before publishing its record.
    func publish(_ record: Machine, stage: URL, mount: LibraryLocation?) throws {
        if let mount {
            try reader.checkMount(mount)
            let entry = GuestStorage(mount: mount, machine: record, macIdentifier: try MachineFiles.platformID(record, at: stage))
            try FileManager.default.moveItem(at: stage, to: entry.folder)
            // A failed registry write leaves a complete, attachable guest on disk.
            try persist(record.name, entry)
        } else {
            try FileManager.default.moveItem(at: stage, to: folder(record.name))
        }
        remember(record)
    }

    /// Validate and register a guest from an independently mounted volume.
    func attach(_ request: Request) async throws -> Response {
        let name = request.name
        guard records[name] == nil, installing == nil else { throw Failure("Name in use or installation in progress.") }
        let mount = try await destination(request)
        let entry = try await StorageIO.read { [reader] in try reader.readAttachment(mount, name: name) }
        try checkPlacement()
        return try register(request, entry: entry)
    }

    private func register(_ request: Request, entry: GuestStorage) throws -> Response {
        let record = entry.machine
        guard !record.mode.requiresLocalLibrary else {
            throw Failure("Dual, private and restricted networks require a local library VM.")
        }
        let id = entry.macIdentifier
        try Hardware.checkResources(record.cpus, record.memory)
        let name = record.name
        let mount = entry.mount
        for other in records.values {
            guard other.instanceID != record.instanceID, other.mac.lowercased() != record.mac.lowercased(),
                  Set(record.prefixes).isDisjoint(with: other.prefixes) else { throw Failure("VM identity, MAC or subnet already registered.") }
            if let id, other.guest == .macos {
                let otherID = try placements[other.name]?.macIdentifier ?? MachineFiles.platformID(other, at: folder(other.name))
                guard id != otherID else { throw Failure("Virtual Mac identity already registered.") }
            }
        }
        try Network.validate(record)
        if let prefix = record.prefix, try routes().contains(where: { $0.intersects(prefix) }) {
            throw Failure("Invalid or conflicting subnet.")
        }
        if request.dryRun == true { return Response(message: "Would attach \(name).") }
        try persist(name, entry)
        remember(record)
        return Response(message: "Attached \(name) from \(mount.url.path).")
    }

    /// Unregister a stopped guest without deleting files or unmounting its disk.
    func detach(_ request: Request) throws -> Response {
        let name = request.name
        guard placements[name] != nil, live[name] == nil else { throw Failure("Select a stopped VM on a dedicated volume.") }
        if request.dryRun == true { return Response(message: "Would detach \(name).") }
        guard request.force else { throw Failure("Confirm with --yes.") }
        try persist(name, nil)
        forget(name)
        return Response(message: "Detached \(name). Files and mount unchanged.")
    }

    /// Migrate an idle library VM while preserving the original for rollback.
    func move(_ request: Request, record: Machine) async throws -> Response {
        let name = record.name
        guard !record.mode.requiresLocalLibrary else {
            throw Failure("Dual, private and restricted networks require a local library VM.")
        }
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
        return try await withInstallation(record.guest, name: name) {
            return try await entry.migrate(from: source, snapshots: oldHistory, reader: reader) {
                try persist(name, entry)
            }
        }
    }
}
