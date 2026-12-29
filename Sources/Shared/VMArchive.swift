import Foundation

/// Host-independent payload of a Spooktacular template. The CLI verifies the OCI digests.
/// Only the daemon interprets the bytes and chooses the local destination.
enum VMArchive {
    static let maxBytes: UInt64 = 1 << 40
    static let headerBytes = 64 * 1024
    private static let magic = Data("SPOOKVM1".utf8)
    private static let zeros = Data(count: 1 << 20)

    /// Exclude the operator's paths, instance and platform IDs, network and lifecycle state.
    struct Metadata: Codable, Sendable {
        let guest: Guest
        let user: String
        let cpus: Int
        let memory: UInt64
        let disk: UInt64
        let layers: Int
        let firstBoot: Bool
        let account: Account?
        let stagedUserData: Bool?

        /// The format supplies sizes only. No path, file permission or link comes from the image.
        fileprivate func members() throws -> [(name: String, limit: UInt64)] {
            guard validIdentifier(user), cpus > 0, memory > 0, memory.isMultiple(of: 1 << 20),
                  disk > 0, disk <= maxBytes, disk.isMultiple(of: 512), (0..<8).contains(layers),
                  account?.offlineKeys != true else {
                throw Failure("Invalid template settings, offline keys or too many disk layers.")
            }
            var files: [(String, UInt64)]
            switch guest {
            case .macos:
                if let fullName = account?.fullName {
                    guard !fullName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                          !fullName.contains("\0") else { throw Failure("Invalid template account name.") }
                }
                files = [("hardware-model", 1 << 20), ("auxiliary.img", gib)]
            case .linux:
                guard !firstBoot, account == nil, stagedUserData != true else {
                    throw Failure("Unexpected macOS provisioning settings on a Linux template.")
                }
                files = [("efi-vars", 64 << 20)]
            }
            files.append(("disk.img", maxBytes))
            for index in 0..<layers { files.append(("overlay-\(index).asif", maxBytes)) }
            return files
        }
    }

    private struct Header: Codable {
        let metadata: Metadata
        let sizes: [UInt64]

        /// Bound every allocation and the entire stream before creating any destination files.
        func byteCount() throws -> UInt64 {
            let members = try metadata.members()
            guard sizes.count == members.count else { throw Failure("Incorrect template file count.") }
            var total = UInt64(headerBytes)
            for (size, member) in zip(sizes, members) {
                guard size > 0, size <= member.limit, size <= maxBytes - total else {
                    throw Failure("Invalid template file size for \(member.name).")
                }
                total += size
            }
            return total
        }

        /// Magic, a big-endian 32-bit JSON length, sorted UTF-8 JSON, then zero padding.
        func encoded() throws -> Data {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            let json = try encoder.encode(self)
            guard json.count <= headerBytes - magic.count - 4 else { throw Failure("Template header too large.") }
            var result = magic
            withUnsafeBytes(of: UInt32(json.count).bigEndian) { result.append(contentsOf: $0) }
            result.append(json)
            result.count = headerBytes
            return result
        }

        static func read(from file: FileHandle) throws -> Header {
            let size = try regularSize(file)
            guard (UInt64(headerBytes)...maxBytes).contains(size) else { throw Failure("Invalid template archive size.") }
            try file.seek(toOffset: 0)
            guard let data = try file.read(upToCount: headerBytes), data.count == headerBytes, data.starts(with: magic) else {
                throw Failure("Expected a Spooktacular v1 template archive.")
            }
            let length = data.dropFirst(magic.count).prefix(4).reduce(0) { ($0 << 8) | Int($1) }
            let start = magic.count + 4
            guard length > 0, length <= headerBytes - start, data[(start + length)...].allSatisfy({ $0 == 0 }),
                  let header = try? JSONDecoder().decode(Header.self, from: data[start..<(start + length)]) else {
                throw Failure("Invalid template header.")
            }
            guard try header.byteCount() == size else { throw Failure("Template archive length mismatch.") }
            return header
        }
    }

    static func write(machine: Machine, directory: URL, to file: FileHandle) throws {
        guard try regularSize(file) == 0, fcntl(file.fileDescriptor, F_GETFL) & O_APPEND == 0 else {
            throw Failure("Template output must be an empty file opened without append mode.")
        }
        let metadata = Metadata(guest: machine.guest, user: machine.user, cpus: machine.cpus, memory: machine.memory,
                                disk: machine.disk, layers: machine.layers ?? 0, firstBoot: machine.firstBoot,
                                account: machine.account, stagedUserData: machine.stagedUserData)
        let directoryFD = try openDirectory(directory)
        defer { close(directoryFD) }
        let inputs = try metadata.members().map { member in
            let fd = openat(directoryFD, member.name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
            guard fd >= 0 else { throw Failure("Cannot open template file \(member.name).") }
            return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        }
        let header = Header(metadata: metadata, sizes: try inputs.map(regularSize))
        _ = try header.byteCount()
        try requireSpace(on: file, for: UInt64(headerBytes))
        try file.seek(toOffset: 0)
        try file.write(contentsOf: header.encoded())
        for (input, size) in zip(inputs, header.sizes) {
            try copy(size, from: input, to: file)
        }
        try file.seek(toOffset: 0)
    }

    /// The caller owns the private staging directory and removes it if import or validation fails.
    static func extract(from file: FileHandle, to directory: URL) throws -> Metadata {
        let header = try Header.read(from: file)
        let directoryFD = try openDirectory(directory)
        defer { close(directoryFD) }
        guard try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty else {
            throw Failure("Template staging directory must be empty.")
        }
        for (member, size) in zip(try header.metadata.members(), header.sizes) {
            let fd = openat(directoryFD, member.name, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
            guard fd >= 0 else { throw Failure("Cannot create template file \(member.name).") }
            let output = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            try copy(size, from: file, to: output)
            try output.close()
        }
        return header.metadata
    }

    private static func openDirectory(_ directory: URL) throws -> Int32 {
        let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw Failure("Expected a template directory without links.") }
        return fd
    }

    private static func regularSize(_ file: FileHandle) throws -> UInt64 {
        var info = stat()
        guard fstat(file.fileDescriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_nlink <= 1, info.st_size >= 0 else {
            throw Failure("Expected a regular template file without links.")
        }
        return UInt64(info.st_size)
    }

    /// Check the actual backing volume, including an operator-provided temporary file.
    static func requireSpace(on file: FileHandle, for bytes: UInt64) throws {
        var fs = statfs()
        guard bytes <= maxBytes, fstatfs(file.fileDescriptor, &fs) == 0,
              let blocks = UInt64(exactly: fs.f_bavail), let size = UInt64(exactly: fs.f_bsize), size > 0,
              blocks >= (gib + bytes + size - 1) / size else {
            throw Failure("Template transfer needs 1 GiB of free space beyond the next write. Check the temporary and VM library volumes.")
        }
    }

    /// Preserve holes even when a registry download materialized the zero bytes.
    private static func copy(_ count: UInt64, from input: FileHandle, to output: FileHandle) throws {
        var remaining = count
        var budget: UInt64 = 0
        while remaining > 0 {
            try Task.checkCancellation()
            if budget == 0 {
                budget = min(64 << 20, remaining)
                try requireSpace(on: output, for: budget)
            }
            try autoreleasepool {
                let limit = min(zeros.count, Int(budget))
                guard let data = try input.read(upToCount: limit), !data.isEmpty else {
                    throw Failure("Template file ended early.")
                }
                var consumed = UInt64(data.count)
                if data == zeros.prefix(data.count) {
                    consumed += try skipHole(in: input, upTo: budget - consumed)
                    let end = try output.offset() + consumed
                    // Some filesystems allocate holes. Extend only through the checked batch.
                    if consumed == budget { try output.truncate(atOffset: end) }
                    try output.seek(toOffset: end)
                } else {
                    try output.write(contentsOf: data)
                }
                remaining -= consumed
                budget -= consumed
            }
        }
    }

    /// APFS can skip large unallocated regions. Never seek past the member boundary.
    /// A filesystem with no SEEK_DATA support falls back to scanning one buffer at a time.
    private static func skipHole(in file: FileHandle, upTo remaining: UInt64) throws -> UInt64 {
        guard remaining > 0 else { return 0 }
        let start = try file.offset()
        let next = lseek(file.fileDescriptor, off_t(start), SEEK_DATA)
        let end: UInt64
        if next >= 0, UInt64(next) >= start {
            end = min(UInt64(next), start + remaining)
        } else if errno == ENXIO {
            end = start + remaining
            guard try regularSize(file) >= end else { throw Failure("Template file ended early.") }
        } else {
            return 0
        }
        try file.seek(toOffset: end)
        return end - start
    }
}
