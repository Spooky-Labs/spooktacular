import Foundation

extension Manager {
    /// Manage snapshots and create templates while holding the machine reservation.
    func capture(_ request: Request, machine: Machine) async throws -> Response {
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
            let restored = try MachineFiles.restore(target, machine: machine, placement: placements[name],
                                                    staged: staged, destination: folder(name))
            remember(restored)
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
}
