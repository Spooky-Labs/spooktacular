import Foundation
import Virtualization

/// Host registration for one guest. Keep enough identity to reserve the name and
/// network during an outage. The on-volume record owns mutable first-boot state.
struct GuestStorage: Codable {
    /// Registered APFS path and filesystem UUID.
    let mount: LibraryLocation
    /// Identity and network reservations when the volume is offline.
    let machine: Machine
    /// Virtual Mac identity, absent for EFI guests.
    let macIdentifier: Data?

    /// Private service-owned directory at the volume root.
    var directory: URL { mount.url.appendingPathComponent("Spooktacular", isDirectory: true) }
    /// Active disk chain, platform files and machine configuration.
    var folder: URL { directory.appendingPathComponent("machine", isDirectory: true) }
    /// Local snapshots stored as copies of stopped machine directories on the dedicated volume.
    var history: URL { directory.appendingPathComponent("snapshots", isDirectory: true) }

    /// Resolves an actual mount. A leftover directory under /Volumes must never
    /// redirect an install to the host boot disk.
    static func mounted(_ path: String) throws -> LibraryLocation {
        guard Request.validMount(path) else { throw Failure("Use a mounted APFS volume under /Volumes.") }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        let values = try url.resourceValues(forKeys: [.volumeUUIDStringKey, .volumeSupportsFileCloningKey])
        var info = statfs()
        guard url.resolvingSymlinksInPath().path == url.path,
              let uuid = values.volumeUUIDString, values.volumeSupportsFileCloning == true,
              statfs(url.path, &info) == 0,
              withUnsafeBytes(of: info.f_mntonname, { String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self) }) == url.path,
              info.f_flags & UInt32(MNT_IGNORE_OWNERSHIP) == 0,
              withUnsafeBytes(of: info.f_fstypename, { String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self) }) == "apfs"
        else { throw Failure("Mount a dedicated APFS volume with ownership enabled at \(path).") }
        return LibraryLocation(url: url, volume: uuid)
    }

    /// Checks the private working directory and creates it if missing, leaving the mount point alone.
    /// A preview returns the proposed path without opening it when the directory is not visible.
    static func prepare(_ mount: LibraryLocation, preview: Bool) throws -> URL {
        let dir = mount.url.appendingPathComponent("Spooktacular", isDirectory: true)
        let fm = FileManager.default
        if !fm.fileExists(atPath: dir.path) {
            if preview { return dir }
            do {
                try fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            } catch {
                throw Failure("Cannot create \(dir.path). Prepare it for the service user with mode 700.")
            }
        }
        try privateDirectory(dir, on: mount)
        guard try fm.contentsOfDirectory(atPath: dir.path).isEmpty else {
            throw Failure("Spooktacular directory already contains data. Use storage attach for an existing VM.")
        }
        return dir
    }

    /// Checks the service owner, permissions and volume of an existing directory.
    static func privateDirectory(_ url: URL, on mount: LibraryLocation) throws {
        let location = try LibraryLocation.validated(url)
        guard location.volume == mount.volume else { throw Failure("Unexpected nested volume.") }
    }

    /// Refuse links or special files supplied by a restored disk, including in
    /// snapshots that could subsequently replace the boot directory.
    static func validateFiles(_ folder: URL) throws {
        let fm = FileManager.default
        guard try fm.attributesOfItem(atPath: folder.path)[.type] as? FileAttributeType == .typeDirectory,
              folder.resolvingSymlinksInPath().path == folder.path,
              try folder.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString ==
                  folder.deletingLastPathComponent().resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString else { throw Failure("Unsafe VM directory.") }
        for file in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            let attrs = try fm.attributesOfItem(atPath: file.path)
            guard attrs[.type] as? FileAttributeType == .typeRegular, attrs[.referenceCount] as? Int == 1 else {
                throw Failure("Unexpected entry in VM directory. Refusing links and special files.")
            }
        }
    }

    /// Verifies the portable identity and boot chain before adoption.
    static func validate(_ vm: Machine, folder: URL) throws -> Data? {
        try validateFiles(folder)
        let disks = try Disks.inspect(folder, count: vm.layers ?? 0)
        guard vm.instanceID != nil, vm.ephemeral != true, validIdentifier(vm.name), validIdentifier(vm.user),
              vm.disk > 0, disks.last?.capacity == Int(exactly: vm.disk),
              VZMACAddress(string: vm.mac) != nil else { throw Failure("Invalid VM identity or disk capacity.") }
        let hw = Hardware(folder: folder)
        if vm.guest == .linux {
            guard FileManager.default.fileExists(atPath: hw.variables.path) else { throw Failure("Missing EFI storage.") }
            return nil
        }
        let id = try Data(contentsOf: hw.identifier)
        guard let model = VZMacHardwareModel(dataRepresentation: try Data(contentsOf: hw.model)), model.isSupported,
              VZMacMachineIdentifier(dataRepresentation: id) != nil,
              (try hw.auxiliary.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) > 0 else {
            throw Failure("Missing Mac platform storage or incompatible hardware.")
        }
        return id
    }

    /// Cross-volume copies cannot use clonefile. Keep them off the VM actor.
    @concurrent static func copy(_ from: URL, to target: URL) async throws {
        try FileManager.default.copyItem(at: from, to: target)
    }
}
