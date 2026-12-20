import Foundation
import Synchronization

/// Operates only on unpublished VM files. The operator authorizes the two guest file writes.
enum GuestPreparation {
    /// Holds the originating connection exclusively during the reverse XPC call.
    final class Caller: Sendable {
        private let connection: Mutex<NSXPCConnection>
        /// Capture the connection on its incoming XPC queue.
        init(_ value: sending NSXPCConnection) { connection = Mutex(value) }
        /// Ask the authenticated operator process to write while the volume is mounted.
        func write(path: String, device: dev_t, user: String) throws {
            try connection.withLock { try requestWrite($0, path: path, device: device, user: user) }
        }
    }

    /// Inherited by the install task, scoped to this request only.
    @TaskLocal static var caller: Caller?

    /// Wait for the guest writer and disk ejection before allowing publication.
    static func stage(_ folder: URL, layers: Int, user: String) async throws {
        guard let caller else { throw Failure("Missing user data connection.") }
        Activity.current?(JobProgress(stage: "Preparing first-boot script"))
        try await StorageIO.write {
            try withVolume(folder, layers: layers) { path, device in
                try caller.write(path: path, device: device, user: user)
            }
        }
    }

    // Synchronous only on a storage worker. Never eject while the writer still holds the mount.
    private static func requestWrite(_ caller: NSXPCConnection, path: String, device: dev_t, user: String) throws {
        let failure = Mutex<String?>("User data writer disconnected.")
        let proxy = caller.synchronousRemoteObjectProxyWithErrorHandler { _ in
            failure.withLock { $0 = "User data writer disconnected." }
        }
        guard let writer = proxy as? UserDataWriter else { throw Failure("Missing user data writer.") }
        writer.stage(path, device: device, user: user) { error in failure.withLock { $0 = error } }
        if let message = failure.withLock({ $0 }) { throw Failure(message) }
    }

    /// A single dictionary from a diskutil property list.
    typealias Row = [String: Any]

    private static func one(_ rows: [Row]?) throws -> Row {
        guard let rows, rows.count == 1 else { throw Failure("Expected one matching guest disk or volume.") }
        return rows[0]
    }

    /// Restrict APFS selection to physical stores from this attachment, then match System and Data.
    static func select(_ containers: [Row], stores: Set<String>) throws -> (container: String, system: String, data: String) {
        var matches: [(String, String, String)] = []
        for item in containers {
            guard let name = item["ContainerReference"] as? String,
                  let physical = item["PhysicalStores"] as? [Row], physical.count == 1,
                  let store = physical[0]["DeviceIdentifier"] as? String, stores.contains(store),
                  let volumes = item["Volumes"] as? [Row] else { continue }
            let data = volumes.filter { ($0["Roles"] as? [String]) == ["Data"] }
            if data.isEmpty { continue }
            let system = try one(volumes.filter { ($0["Roles"] as? [String]) == ["System"] })
            let target = try one(data)
            guard let s = system["DeviceIdentifier"] as? String, let d = target["DeviceIdentifier"] as? String,
                  target["Locked"] as? Bool != true else { throw Failure("Guest Data volume is locked or unavailable.") }
            matches.append((name, s, d))
        }
        guard matches.count == 1 else { throw Failure("Cannot identify a unique guest Data volume.") }
        return matches[0]
    }

    /// Refuse unrelated System and Data volumes, even on the same guest disk.
    static func verifyGroup(_ groups: [Row], system: String, data: String) throws {
        _ = try one(groups.filter { group in
            let devices = (group["Volumes"] as? [Row] ?? []).compactMap { $0["DeviceIdentifier"] as? String }
            return devices.contains(system) && devices.contains(data)
        })
    }

    /// diskutil may omit MountPoint or return an empty string for an unmounted volume.
    static func unmounted(_ info: Row, device: String) -> Bool {
        guard info["DeviceIdentifier"] as? String == device, info["Mounted"] as? Bool != true else { return false }
        return info["MountPoint"] == nil || info["MountPoint"] as? String == ""
    }

    private static func run(_ args: [String]) throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        process.arguments = args
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw Failure("diskutil failed during guest disk \(args[0]). Check disk availability and macOS privacy permissions.")
        }
        return output
    }

    private static func plist(_ args: [String]) throws -> Row {
        guard let result = try PropertyListSerialization.propertyList(from: run(args), format: nil) as? Row else {
            throw Failure("Invalid diskutil reply.")
        }
        return result
    }

    /// The backing files must stay in place until an operator can confirm detachment.
    struct AttachedDisk: LocalizedError {
        /// Recovery guidance for the originating create operation.
        let errorDescription: String?
    }

    private static func discover(stores: Set<String>) throws -> (container: String, system: String, data: String) {
        guard !stores.isEmpty else { throw Failure("Guest disk has no APFS physical store.") }
        // Disk Arbitration can finish attaching the partitions before synthesizing APFS.
        for attempt in 0..<12 {
            let containers = try plist(["apfs", "list", "-plist"])["Containers"] as? [Row] ?? []
            let available = containers.contains { item in
                let physical = item["PhysicalStores"] as? [Row] ?? []
                return physical.contains { stores.contains($0["DeviceIdentifier"] as? String ?? "") }
                    && (item["Volumes"] as? [Row] ?? []).contains { ($0["Roles"] as? [String]) == ["Data"] }
            }
            if available { return try select(containers, stores: stores) }
            if attempt < 11 { Thread.sleep(forTimeInterval: 1) }
        }
        throw Failure("Timed out waiting for guest APFS volumes.")
    }

    /// Attach the unpublished stack without automounting, mount only Data and always attempt ejection.
    static func withVolume(_ folder: URL, layers: Int, write: (String, dev_t) throws -> Void) throws {
        let mount = "/private/tmp/spook-guest-" + UUID().uuidString
        guard mkdir(mount, 0o700) == 0 else { throw Failure("Cannot reserve private guest mount.") }
        defer { _ = rmdir(mount) } // Never recurse into a mount on failure.
        _ = try Disks.inspect(folder, count: layers)
        var args = ["image", "attach", "--plist", "--noMount", "--nobrowse", folder.appendingPathComponent("disk.img").path]
        for index in 0..<layers {
            args += ["--shadow", folder.appendingPathComponent("overlay-\(index).asif").path]
        }
        let attachment = try run(args)
        guard let reply = try? PropertyListSerialization.propertyList(from: attachment, format: nil) as? Row,
              let entries = reply["system-entities"] as? [Row],
              let whole = try? one(entries.filter { $0["content-hint"] as? String == "GUID_partition_scheme" })["dev-entry"] as? String,
              whole.wholeMatch(of: #/disk[0-9]+/#) != nil else {
            throw AttachedDisk(errorDescription: "Unknown attachment. Check diskutil list before removing \(folder.path).")
        }
        let result = Result<Void, Error> {
            let stores = Set(entries.filter { $0["content-hint"] as? String == "Apple_APFS" }
                .compactMap { $0["dev-entry"] as? String }.filter { $0.hasPrefix(whole + "s") })
            let match = try discover(stores: stores)
            let list = try plist(["apfs", "listVolumeGroups", "-plist", match.container])
            let group = try one(list["Containers"] as? [Row])
            try verifyGroup(group["VolumeGroups"] as? [Row] ?? [], system: match.system, data: match.data)
            guard try unmounted(plist(["info", "-plist", match.data]), device: match.data) else {
                throw Failure("Guest Data is already mounted.")
            }
            _ = try run(["mount", "nobrowse", "-mountOptions", "owners,nodev,nosuid,noexec", "-mountPoint", mount, match.data])
            let info = try plist(["info", "-plist", match.data])
            var s = stat()
            guard info["MountPoint"] as? String == mount, info["DeviceIdentifier"] as? String == match.data,
                  lstat(mount, &s) == 0 else { throw Failure("Guest mount identity changed.") }
            try write(mount, s.st_dev)
        }
        do { _ = try run(["eject", whole]) }
        catch { throw AttachedDisk(errorDescription: "Could not eject guest disk \(whole). Eject it before removing \(folder.path).") }
        try result.get()
    }
}
