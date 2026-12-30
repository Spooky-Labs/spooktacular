import Foundation

/// Disk operations shared by library machines, dedicated guests, snapshots and templates.
/// Callers own the reservation for the affected name and commit in-memory changes after success.
enum MachineFiles {
    /// Decode the saved machine in a VM or catalog directory.
    static func readRecord(_ url: URL) throws -> Machine {
        try JSONDecoder().decode(Machine.self, from: Data(contentsOf: url.appendingPathComponent("config.json")))
    }

    /// Atomically update the machine record without writing the original request.
    static func save(_ machine: Machine, to directory: URL) throws {
        let data = try JSONEncoder().encode(machine)
        try data.write(to: directory.appendingPathComponent("config.json"), options: .atomic)
    }

    /// Read the persistent Mac identifier. EFI guests have no virtual Mac identity.
    static func platformID(_ machine: Machine, at folder: URL) throws -> Data? {
        guard machine.guest == .macos else { return nil }
        return try Data(contentsOf: Hardware(folder: folder).identifier)
    }

    /// List visible entries in stable name order, including their provisioning state.
    static func catalog(_ directory: URL) throws -> Response {
        let entries = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil,
                                                                 options: .skipsHiddenFiles)
        return Response(message: try entries.sorted { $0.path < $1.path }.map {
            let machine = try readRecord($0)
            return "\($0.lastPathComponent)\t\(machine.guest.rawValue)\t\(machine.firstBoot ? "unprovisioned" : "provisioned")"
        }.joined(separator: "\n"))
    }

    /// Distinguish a missing snapshot or template from other filesystem failures.
    static func requireEntry(_ url: URL, snapshotOf vm: String? = nil) throws {
        do { _ = try FileManager.default.attributesOfItem(atPath: url.path) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            if let vm { throw Failure("Unknown snapshot '\(url.lastPathComponent)' for \(vm). Run spook snapshot list \(vm).") }
            throw Failure("Unknown template '\(url.lastPathComponent)'. Run spook template list.")
        }
    }

    /// Rename an entry out of the visible catalog before deleting its contents.
    static func discard(_ url: URL) throws {
        let tomb = url.deletingLastPathComponent().appendingPathComponent(".removed-\(UUID())")
        try FileManager.default.moveItem(at: url, to: tomb)
        try FileManager.default.removeItem(at: tomb)
    }

    /// Verify that every snapshot belongs to the guest before moving or registering it.
    static func validateHistory(_ directory: URL, record: Machine, id: Data?) throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            for label in try FileManager.default.contentsOfDirectory(atPath: directory.path) {
                guard validIdentifier(label) else { throw Failure("Unexpected snapshot entry.") }
                let snap = directory.appendingPathComponent(label)
                try GuestStorage.validateFiles(snap)
                let saved = try readRecord(snap)
                guard saved.name == record.name, saved.instanceID == record.instanceID, saved.mac == record.mac,
                      saved.sameNetwork(as: record), saved.guest == record.guest,
                      try GuestStorage.validate(saved, folder: snap) == id else { throw Failure("Snapshot identity mismatch.") }
            }
        }
    }

    /// Validate the saved identity and staged boot chain before swapping directories on the same volume.
    static func restore(_ target: URL, machine: Machine, placement: GuestStorage?, staged: URL, destination: URL) throws -> Machine {
        let name = machine.name
        if placement != nil { try GuestStorage.validateFiles(target) }
        let restored = try readRecord(target)
        guard restored.name == name, restored.instanceID == machine.instanceID, restored.mac == machine.mac else {
            throw Failure("Snapshot belongs to another VM.")
        }
        guard restored.sameNetwork(as: machine), restored.guest == machine.guest else {
            throw Failure("Snapshot networking or guest OS differs from the registered VM.")
        }
        if let entry = placement {
            guard try GuestStorage.validate(restored, folder: target) == entry.macIdentifier else {
                throw Failure("Snapshot identity mismatch.")
            }
        }
        try Disks.clone(target, to: staged)
        _ = try Disks.attachment(staged, count: restored.layers ?? 0)
        guard renamex_np(staged.path, destination.path, UInt32(RENAME_SWAP)) == 0 else {
            throw Failure("Could not atomically restore snapshot.")
        }
        return restored
    }
}
