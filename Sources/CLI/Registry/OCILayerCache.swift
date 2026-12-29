import Foundation

/// Optional per-operator cache of downloaded chunks for interrupted transfers and related images.
/// Only files named by a validated digest participate. Eviction never touches imported templates.
struct OCILayerCache: Sendable {
    let directory: URL
    let limit: UInt64

    static func configured(environment: [String: String] = ProcessInfo.processInfo.environment) throws -> Self? {
        let value = environment["SPOOK_OCI_CACHE_GIB"] ?? "8"
        guard value != "0" else { return nil }
        guard let size = UInt64(value), (1...1024).contains(size) else {
            throw Failure("SPOOK_OCI_CACHE_GIB must be a whole number from 0 to 1024.", code: 2)
        }
        return try userCache(limit: size * gib)
    }

    static func userCache(limit: UInt64) throws -> Self {
        let base = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return try Self(directory: base.appendingPathComponent("com.spooktacular.cli.oci-v1"), limit: limit)
    }

    init(directory: URL, limit: UInt64) throws {
        self.directory = directory
        self.limit = limit
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        var info = stat()
        guard lstat(directory.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              info.st_uid == geteuid(), info.st_mode & 0o777 == 0o700 else {
            throw Failure("Registry layer cache must be private to the operator (mode 700).")
        }
    }

    func read(_ descriptor: OCIImage.Descriptor) -> Data? {
        guard OCIDigest.valid(descriptor.digest), (1...OCIImage.chunkSize).contains(descriptor.size) else { return nil }
        let url = directory.appendingPathComponent(String(descriptor.digest.dropFirst(7)))
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1,
              info.st_size == descriptor.size,
              let data = try? file.read(upToCount: descriptor.size), data.count == descriptor.size,
              OCIImage.digest(data) == descriptor.digest else { return nil }
        _ = futimes(fd, nil)
        return data
    }

    struct Summary: Codable {
        var layers = 0
        var bytes: UInt64 = 0
        let limitBytes: UInt64
        let removed: Bool
    }

    private struct Entry {
        let url: URL
        let size: UInt64
        let date: Date

        func remove() throws {
            guard unlink(url.path) == 0 || errno == ENOENT else { throw Failure("Cannot remove a cached OCI layer.") }
        }
    }

    /// Eviction and explicit pruning use the same allowlist and interprocess lock.
    private func locked<T>(_ operation: ([Entry]) throws -> T) throws -> T {
        let lock = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard lock >= 0 else { throw Failure("Cannot open the layer cache.") }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw Failure("The layer cache is busy. Retry shortly.") }
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        var entries = [Entry]()
        for url in files where url.lastPathComponent.wholeMatch(of: #/[a-f0-9]{64}/#) != nil {
            var info = stat()
            guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == geteuid(),
                  info.st_nlink == 1, info.st_size >= 0 else { continue }
            let date = Date(timeIntervalSince1970: Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9)
            entries.append(Entry(url: url, size: UInt64(info.st_size), date: date))
        }
        return try operation(entries)
    }

    func summary(before cutoff: Date = .distantFuture, remove: Bool = false) throws -> Summary {
        try locked { entries in
            var report = Summary(limitBytes: limit, removed: remove)
            for entry in entries where entry.date < cutoff {
                if remove { try entry.remove() }
                report.layers += 1
                report.bytes += entry.size
            }
            return report
        }
    }

    func store(_ data: Data, digest: String, reserve: UInt64 = 0) throws {
        guard OCIDigest.valid(digest), data.count <= limit else { return }
        try locked { entries in
            let file = directory.appendingPathComponent(String(digest.dropFirst(7)))
            let existing = entries.filter { $0.url.lastPathComponent != file.lastPathComponent }
            var total = existing.reduce(UInt64(data.count)) { $0 + $1.size }
            for entry in existing.sorted(by: { $0.date < $1.date }) where total > limit {
                try entry.remove()
                total -= entry.size
            }
            let free = try FileManager.default.attributesOfFileSystem(forPath: directory.path)[.systemFreeSize] as? NSNumber
            guard let free, free.uint64Value > 2 * gib + UInt64(data.count) + reserve else { return }
            try data.write(to: file, options: .atomic)
        }
    }
}
