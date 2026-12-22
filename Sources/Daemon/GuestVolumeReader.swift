import Foundation

/// Read-only checks for a dedicated guest volume. Storage workers can validate a registration
/// without capturing the manager or accessing its mutable inventory.
struct GuestVolumeReader: Sendable {
    /// Resolve a path to its current APFS mount and volume identity.
    let resolveMount: @Sendable (String) throws -> LibraryLocation

    /// Check for a replacement volume at the same path.
    func checkMount(_ mount: LibraryLocation) throws {
        guard try resolveMount(mount.url.path).volume == mount.volume else {
            throw Failure("The registered APFS volume has changed.")
        }
    }

    /// Read the current configuration only if it still matches the registered guest.
    func current(_ entry: GuestStorage) throws -> Machine {
        try checkMount(entry.mount)
        try GuestStorage.privateDirectory(entry.directory, on: entry.mount)
        try GuestStorage.validateFiles(entry.folder)
        let record = try MachineFiles.readRecord(entry.folder)
        guard record.name == entry.machine.name, record.instanceID == entry.machine.instanceID,
              record.mac == entry.machine.mac, record.subnet == entry.machine.subnet,
              record.guest == entry.machine.guest, record.ephemeral != true,
              try MachineFiles.platformID(record, at: entry.folder) == entry.macIdentifier else {
            throw Failure("Guest identity changed. Check the mounted volume.")
        }
        if FileManager.default.fileExists(atPath: entry.history.path) {
            try GuestStorage.privateDirectory(entry.history, on: entry.mount)
        }
        return record
    }

    /// Validate a candidate attachment and its history before the manager reserves its identity.
    func readAttachment(_ mount: LibraryLocation, name: String) throws -> GuestStorage {
        let dir = mount.url.appendingPathComponent("Spooktacular", isDirectory: true)
        try GuestStorage.privateDirectory(dir, on: mount)
        let path = dir.appendingPathComponent("machine", isDirectory: true)
        try GuestStorage.validateFiles(path)
        let record = try MachineFiles.readRecord(path)
        guard record.name == name else { throw Failure("The stored VM name does not match \(name).") }
        let id = try GuestStorage.validate(record, folder: path)
        let entry = GuestStorage(mount: mount, machine: record, macIdentifier: id)
        _ = try current(entry)
        try MachineFiles.validateHistory(entry.history, record: record, id: id)
        return entry
    }

    /// Probe the prepared directory without creating it or writing a file.
    func inspect(_ path: String, expected: String?) -> StorageInspection {
        var result = StorageInspection(serviceUID: geteuid(), expectedVolume: expected)
        do {
            let mount = try resolveMount(path)
            result.mountedVolume = mount.volume
            guard expected == nil || expected == mount.volume else {
                throw Failure("The registered APFS volume has changed. Remount the original volume.")
            }
            guard let dir = try GuestStorage.preparedDirectory(mount) else {
                throw Failure("Missing Spooktacular directory. Prepare it for the service account with mode 700.")
            }
            result.directoryVerified = true
            _ = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            result.readable = true
        } catch {
            let reason = StorageIO.diagnostic(error).localizedDescription
            result.failure = result.mountedVolume == nil
                ? "Verify that the intended APFS volume is mounted here with ownership enabled. " + reason
                : reason
        }
        return result
    }
}
