import Foundation
import Virtualization
import Synchronization

/// Bound the number of filesystem calls awaiting user consent. A timed-out
/// read cannot publish a result or make a change when the prompt is dismissed.
enum StorageIO {
    private static let workers: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.spooktacular.app.storage"
        queue.maxConcurrentOperationCount = 4
        return queue
    }()

    /// Run a read-only probe outside the cooperative pool and the VM actor.
    static func read<T: Sendable>(timeout: DispatchTimeInterval = .seconds(5),
                                  _ work: @escaping @Sendable () throws -> T) async throws -> T {
        try Task.checkCancellation()
        let value: T = try await withCheckedThrowingContinuation { continuation in
            let pending = Mutex<CheckedContinuation<T, any Error>?>(continuation)
            @Sendable func finish(_ result: Result<T, any Error>) {
                let waiter = pending.withLock { value in
                    defer { value = nil }
                    return value
                }
                waiter?.resume(with: result)
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                finish(.failure(Failure("Storage check timed out. Check the mount and look for a Spooktacular privacy prompt on the host.")))
            }
            workers.addOperation {
                guard pending.withLock({ $0 != nil }) else { return }
                do { finish(.success(try work())) }
                catch { finish(.failure(diagnostic(error))) }
            }
        }
        try Task.checkCancellation()
        return value
    }

    /// Keep the reservation until a mutating call has actually finished.
    static func write<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try Task.checkCancellation()
        return try await withCheckedThrowingContinuation { continuation in
            workers.addOperation {
                do { continuation.resume(returning: try work()) }
                catch { continuation.resume(throwing: diagnostic(error)) }
            }
        }
    }

    /// macOS can reject a file operation through either Unix permissions or privacy policy.
    static func diagnostic(_ error: any Error) -> any Error {
        let e = error as NSError
        if (e.domain == NSPOSIXErrorDomain && [Int(EACCES), Int(EPERM)].contains(e.code)) ||
            (e.domain == NSCocoaErrorDomain && [NSFileReadNoPermissionError, NSFileWriteNoPermissionError].contains(e.code)) {
            return Failure("Storage access denied to spookd. Check service account ownership, folder mode 700 and Spooktacular access in Privacy & Security on the host.")
        }
        return error
    }
}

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

    /// Only a definite ENOENT permits creation. Never treat a denied lookup as an empty mount.
    static func emptyDirectory(_ mount: LibraryLocation) throws -> URL? {
        guard let dir = try preparedDirectory(mount) else { return nil }
        let contents = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        guard contents.isEmpty else {
            throw Failure("Spooktacular directory already contains data. Use storage attach for an existing VM.")
        }
        return dir
    }

    /// Validate the directory before asking macOS for access to its contents.
    static func preparedDirectory(_ mount: LibraryLocation) throws -> URL? {
        let dir = mount.url.appendingPathComponent("Spooktacular", isDirectory: true)
        var info = stat()
        guard lstat(dir.path, &info) == 0 else {
            let code = errno
            if code == ENOENT { return nil }
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        guard info.st_mode & S_IFMT == S_IFDIR else { throw Failure("Expected a private Spooktacular directory without links.") }
        try privateDirectory(dir, on: mount)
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
