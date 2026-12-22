import Foundation

/// A private APFS library directory paired with the identity of its mounted volume.
struct LibraryLocation: Codable {
    /// The registered directory on the selected volume.
    let url: URL
    /// The volume identifier used to detect a missing or replaced mount.
    let volume: String

    /// Verifies a mounted APFS directory, its ownership, and its private permissions before registration.
    static func validated(_ url: URL) throws -> LibraryLocation {
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
        let resource = try resolved.resourceValues(forKeys: [.volumeUUIDStringKey, .isDirectoryKey, .volumeSupportsFileCloningKey])
        var info = statfs()
        guard resolved.path == url.standardizedFileURL.path, resource.isDirectory == true,
              resource.volumeSupportsFileCloning == true, let uuid = resource.volumeUUIDString,
              statfs(resolved.path, &info) == 0,
              withUnsafeBytes(of: info.f_fstypename, { String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self) }) == "apfs"
        else { throw Failure("Select a mounted APFS directory without symbolic links.") }
        let attrs = try FileManager.default.attributesOfItem(atPath: resolved.path)
        let owner = attrs[.ownerAccountID] as? UInt32
        let mode = attrs[.posixPermissions] as? Int
        guard owner == geteuid(), mode == 0o700 else {
            let uid = owner.map(String.init) ?? "unknown"
            let permissions = mode.map { String($0, radix: 8) } ?? "unknown"
            throw Failure("Found UID \(uid), mode \(permissions). Use the service account (UID \(geteuid())) and mode 700.")
        }
        return LibraryLocation(url: resolved, volume: uuid)
    }

    /// Checks that the registered directory still belongs to the original volume.
    func check() throws {
        guard try Self.validated(url).volume == volume else { throw Failure("Storage volume changed. Remount the registered volume.") }
    }
}

/// Measures disk usage and enumerates cached restore images.
enum LibraryStorage {
    /// Returns the number of free bytes on the filesystem containing the library.
    static func available(_ root: URL) throws -> UInt64 {
        let attributes = try FileManager.default.attributesOfFileSystem(forPath: root.path)
        guard let bytes = attributes[.systemFreeSize] as? NSNumber else { throw Failure("Cannot determine available storage.") }
        return bytes.uint64Value
    }

    /// Measures apparent size and allocated blocks for a library entry.
    static func measure(_ path: URL) throws -> StorageItem {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .fileAllocatedSizeKey]
        var logical: UInt64 = 0, allocated: UInt64 = 0
        func add(_ url: URL) throws {
            let value = try url.resourceValues(forKeys: keys)
            guard value.isRegularFile == true, value.isSymbolicLink != true else { return }
            logical += UInt64(value.fileSize ?? 0)
            allocated += UInt64(value.fileAllocatedSize ?? 0)
        }
        if path.hasDirectoryPath {
            var failure: Error?
            guard let items = FileManager.default.enumerator(at: path, includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles], errorHandler: { _,error in failure = error; return false })
            else { throw Failure("Cannot read storage.") }
            for case let url as URL in items { try add(url) }
            if let failure { throw failure }
        } else { try add(path) }
        return StorageItem(name: path.lastPathComponent, logicalBytes: logical, allocatedBytes: allocated)
    }

    /// Lists eligible restore images in the cache, excluding symbolic links.
    static func images(_ directory: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            .filter { url in
                let name = url.lastPathComponent
                guard name.wholeMatch(of: #/macOS-[a-zA-Z0-9._-]+\.ipsw/#) != nil else { return false }
                let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                return info.isRegularFile == true && info.isSymbolicLink != true
            }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedDescending }
    }
}
