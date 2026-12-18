import Foundation

extension GuestStorage {
    /// Stage a stopped guest and its snapshots, keeping the originals until registration succeeds.
    ///
    /// The manager reserves the name and destination across both copies. The final renames and
    /// registration run together on the main actor without suspension.
    @MainActor
    func migrate(from source: URL, snapshots oldHistory: URL, reader: GuestVolumeReader,
                 register: () throws -> Void) async throws -> Response {
        let fm = FileManager.default
        let record = machine
        let name = record.name
        let id = macIdentifier
        let stage = self.directory.appendingPathComponent(".copy-\(UUID())")
        defer { try? fm.removeItem(at: stage) }
        try await GuestStorage.copy(source, to: stage)
        try reader.checkMount(mount)
        guard try GuestStorage.validate(record, folder: stage) == id else { throw Failure("Copied identity mismatch.") }
        let hasHistory = fm.fileExists(atPath: oldHistory.path)
        let stagedHistory = self.directory.appendingPathComponent(".history-\(UUID())")
        defer { try? fm.removeItem(at: stagedHistory) }
        var copiedHistory = false
        var committed = false
        defer {
            if !committed && copiedHistory { try? fm.removeItem(at: self.history) }
        }
        if hasHistory {
            try await GuestStorage.copy(oldHistory, to: stagedHistory)
            try reader.checkMount(mount)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stagedHistory.path)
            try MachineFiles.validateHistory(stagedHistory, record: record, id: id)
            try fm.moveItem(at: stagedHistory, to: self.history)
            copiedHistory = true
        }
        try reader.checkMount(mount)
        try fm.moveItem(at: stage, to: self.folder)
        // Keep the old data until both registration and the same-volume rename succeed.
        let backup = source.deletingLastPathComponent().appendingPathComponent(".moved-\(name)-\(UUID())")
        let past = oldHistory.deletingLastPathComponent().appendingPathComponent(backup.lastPathComponent)
        do {
            try fm.moveItem(at: source, to: backup)
            do {
                if hasHistory { try fm.moveItem(at: oldHistory, to: past) }
                try register()
            } catch {
                if hasHistory { try? fm.moveItem(at: past, to: oldHistory) }
                try fm.moveItem(at: backup, to: source)
                throw error
            }
        } catch {
            try? fm.moveItem(at: self.folder, to: stage)
            throw error
        }
        committed = true
        return Response(message: "Moved \(name) to \(mount.url.path). Retained original at \(backup.path)" +
                        (hasHistory ? " and \(past.path)" : "") + ". Verify the guest before removing the backup.")
    }
}
