import Foundation
import Synchronization

/// Private payload for the signed local writer. The daemon never receives these bytes.
struct GuestFiles: Codable, Sendable {
    /// Optional first-boot Bash script.
    let script: Data?
    /// Canonical OpenSSH records without options or comments.
    let keys: [String]

    /// Bound the input and revalidate it on both sides of the privilege boundary.
    func validate() throws {
        if let script {
            guard GuestScript.isValid(script) else { throw Failure("Invalid first-boot script.") }
        }
        guard script != nil || !keys.isEmpty, keys.count <= 64 else {
            throw Failure("Supply a script or up to 64 offline SSH public keys.", code: 2)
        }
        for key in keys {
            let parts = key.split(separator: " ", omittingEmptySubsequences: false)
            guard parts.count == 2, key.utf8.count <= 8192, supportedKeyTypes.contains(parts[0]),
                  let blob = Data(base64Encoded: String(parts[1])), blob.count > 4 + parts[0].utf8.count,
                  blob.prefix(4).elementsEqual([0, 0, 0, UInt8(parts[0].utf8.count)]),
                  blob.dropFirst(4).starts(with: parts[0].utf8) else {
                throw Failure("Invalid offline SSH public key.", code: 2)
            }
        }
    }
}

/// One callback, on the same authenticated connection as create. No file path or script in Request.
final class GuestFileWriter: NSObject, UserDataWriter, Sendable {
    private let payload: Mutex<GuestFiles?>
    private let noInput: Bool

    /// Retain the validated payload until the service requests its single write.
    init(files: GuestFiles, noInput: Bool) {
        payload = Mutex(files)
        self.noInput = noInput
    }

    /// Authorize only the first request and report the result to the service.
    func stage(_ path: String, device: Int32, user: String, reply: @escaping @Sendable (String?) -> Void) {
        do {
            guard let data = payload.withLock({ value in defer { value = nil }; return value }) else {
                throw Failure("Already received a guest file request.")
            }
            try GuestScript.authorize(data, path: path, device: device, user: user, noInput: noInput)
            reply(nil)
        } catch { reply(error.localizedDescription) }
    }
}

/// The CLI keeps user data out of command arguments, service logs and machine records.
enum GuestScript {
    /// Maximum accepted script length in bytes.
    static let limit = 1024 * 1024
    /// Private entry point for the installed, signed CLI under sudo.
    static let writerFlag = "--internal-stage-guest-files"
    /// Fixed guest filename beneath Library.
    static let script = "spooktacular-user-data.sh"
    /// Fixed guest LaunchDaemon filename.
    static let job = "com.spooktacular.user-data.plist"

    /// Use the same script constraints before staging and in the privileged writer.
    static func isValid(_ bytes: Data) -> Bool {
        !bytes.isEmpty && bytes.count <= limit && !bytes.contains(0) && String(data: bytes, encoding: .utf8) != nil
    }

    /// Read a bounded regular file before asking the service to create anything.
    static func read(_ path: String) throws -> Data {
        let fd = open(path, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { throw Failure("Cannot open --user-data file.", code: 2) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var s = stat()
        guard fstat(file.fileDescriptor, &s) == 0, s.st_mode & S_IFMT == S_IFREG,
              s.st_size > 0, s.st_size <= limit,
              let bytes = try file.read(upToCount: limit + 1), bytes.count == s.st_size,
              isValid(bytes) else {
            throw Failure("--user-data requires a nonempty UTF-8 Bash file up to 1 MiB without NUL bytes.", code: 2)
        }
        return bytes
    }

    /// Run the installed writer with terminal authorization or noninteractive sudo.
    static func authorize(_ files: GuestFiles, path: String, device: dev_t, user: String, noInput: Bool) throws {
        let executable = "/Applications/Spooktacular.app/Contents/Helpers/spook"
        let verify = Process()
        verify.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        verify.arguments = ["--verify", "--strict", "-R=" + requirement("com.spooktacular.app.cli"), executable]
        verify.standardInput = FileHandle.nullDevice
        try verify.run()
        verify.waitUntilExit()
        guard verify.terminationStatus == 0 else { throw Failure("Cannot verify the installed Spooktacular writer.") }
        // Use an anonymous regular file so sudo can read the terminal separately from stdin.
        guard let tmp = tmpfile() else { throw Failure("Cannot stage guest files.") }
        defer { fclose(tmp) }
        let input = FileHandle(fileDescriptor: fileno(tmp), closeOnDealloc: false)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        try input.write(contentsOf: encoder.encode(files))
        try input.seek(toOffset: 0)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        process.arguments = (noInput ? ["-n"] : []) + ["--", executable,
                                                       writerFlag, path, String(device), user]
        process.standardInput = input
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw Failure("Could not stage guest files. Check sudo authorization, disk access and the installed Spooktacular version.")
        }
    }

    /// Private sudo entry point. Validate the mount again after authorization, then use pinned descriptors.
    static func writeAsAdministrator(_ args: [String]) throws {
        guard geteuid() == 0, args.count == 3, validIdentifier(args[2]),
              args[0].wholeMatch(of: #//private/tmp/spook-guest-[A-F0-9-]{36}/#) != nil,
              let device = dev_t(args[1]) else { throw Failure("Invalid guest mount request.") }
        let fd = try openMount(args[0], device: device)
        defer { close(fd) }
        let input = FileHandle.standardInput
        var info = stat()
        guard fstat(input.fileDescriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_size > 0, info.st_size <= 2 * limit,
              let bytes = try input.read(upToCount: 2 * limit + 1), bytes.count == info.st_size else {
            throw Failure("Invalid guest file input.")
        }
        let files = try JSONDecoder().decode(GuestFiles.self, from: bytes)
        try writeGuestFiles(root: fd, device: device, owner: 0, group: 0, user: args[2], scriptBytes: files.script, keys: files.keys)
    }

    /// Return a descriptor for an isolated APFS volume, never the host filesystem.
    static func openMount(_ path: String, device: dev_t) throws -> Int32 {
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC)
        guard fd >= 0 else { throw Failure("Cannot open the mounted guest Data volume.") }
        var s = stat(), host = stat(), fs = statfs()
        let flags = UInt32(MNT_NODEV | MNT_NOSUID | MNT_NOEXEC | MNT_DONTBROWSE)
        guard fstat(fd, &s) == 0, s.st_dev == device, lstat("/Library", &host) == 0,
              device != host.st_dev, fstatfs(fd, &fs) == 0, fs.f_flags & flags == flags,
              fs.f_flags & UInt32(MNT_IGNORE_OWNERSHIP | MNT_RDONLY | MNT_ROOTFS) == 0,
              withUnsafeBytes(of: fs.f_fstypename, { String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self) }) == "apfs",
              withUnsafeBytes(of: fs.f_mntonname, { String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self) }) == path
        else {
            close(fd)
            throw Failure("Guest mount changed or lacks ownership and isolation protections.")
        }
        return fd

    }

    /// The guest owns this job. A claim prevents reruns after interrupted or failed workloads.
    static func launchJob(user: String) throws -> Data {
        guard validIdentifier(user) else { throw Failure("Invalid first-boot account.") }
        let command = """
        set -eu
        umask 077
        export PATH=/usr/bin:/bin:/usr/sbin:/sbin
        test "$(/usr/sbin/sysctl -n kern.hv_vmm_present)" = 1 || exit 78
        state=/private/var/db/com.spooktacular.user-data
        /bin/mkdir "$state" || exit 73
        finish() {
            rc=$?
            printf '%s\\n' "$rc" > "$state/exit-code" || true
            /bin/rm -f /Library/LaunchDaemons/\(job) /Library/\(script)
        }
        trap finish EXIT
        for ((i=0; i<180; i++)); do
            if /usr/bin/id -u "$1" >/dev/null 2>&1 && test -d "/Users/$1"; then
                /bin/bash /Library/\(script)
                exit 0
            fi
            /bin/sleep 1
        done
        exit 75
        """
        let plist: [String: Any] = [
            "Label": "com.spooktacular.user-data", "RunAtLoad": true,
            "ProgramArguments": ["/bin/bash", "-c", command, "spook-user-data", user]
        ]
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    }

    /// Create new root-owned files relative to the pinned Data mount without following links.
    static func writeGuestFiles(root: Int32, device: dev_t, owner: uid_t, group: gid_t,
                          user: String, scriptBytes: Data?, keys: [String] = []) throws {
        guard validIdentifier(user) else { throw Failure("Invalid first-boot account.") }
        try GuestFiles(script: scriptBytes, keys: keys).validate()
        func folder(_ parent: Int32, _ leaf: String) throws -> Int32 {
            let fd = openat(parent, leaf, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else { throw Failure("Unsafe or missing guest directory.") }
            var s = stat()
            guard fstat(fd, &s) == 0, s.st_dev == device, s.st_uid == owner,
                  s.st_mode & 0o022 == 0 else {
                close(fd)
                throw Failure("Unsafe or missing guest directory.")
            }
            return fd
        }
        func create(_ parent: Int32, _ name: String, _ bytes: Data, _ mode: mode_t) throws {
            let fd = openat(parent, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard fd >= 0 else { throw Failure("Cannot create guest files. Check for existing files and privacy restrictions.") }
            let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            try file.write(contentsOf: bytes)
            guard fchown(fd, owner, group) == 0, fchmod(fd, mode) == 0 else {
                throw Failure("Cannot create guest files. Check for existing files and privacy restrictions.")
            }
            try file.synchronize()
            try file.close()
        }
        if !keys.isEmpty {
            func directory(_ parent: Int32, _ leaf: String) throws -> Int32 {
                guard mkdirat(parent, leaf, 0o700) == 0 else {
                    throw Failure("Cannot create guest SSH directory. Check for existing files or access restrictions.")
                }
                let fd = try folder(parent, leaf)
                guard fchown(fd, owner, group) == 0, fchmod(fd, 0o755) == 0 else {
                    close(fd)
                    throw Failure("Cannot set guest SSH directory permissions.")
                }
                return fd
            }
            let top = try folder(root, "private")
            defer { close(top) }
            let etc = try folder(top, "etc")
            defer { close(etc) }
            let ssh = try folder(etc, "ssh")
            defer { close(ssh) }
            let configs = try folder(ssh, "sshd_config.d")
            defer { close(configs) }
            let managed = try directory(ssh, "spooktacular")
            defer { close(managed) }
            let accounts = try directory(managed, "authorized_keys")
            defer { close(accounts) }
            let config = "AuthorizedKeysFile .ssh/authorized_keys /etc/ssh/spooktacular/authorized_keys/%u\n"
            try create(accounts, user, Data((keys.joined(separator: "\n") + "\n").utf8), 0o644)
            try create(configs, "50-spooktacular.conf", Data(config.utf8), 0o644)
        }
        guard let scriptBytes else { return }
        let library = try folder(root, "Library")
        defer { close(library) }
        let jobs = try folder(library, "LaunchDaemons")
        defer { close(jobs) }
        let bytes = try launchJob(user: user)
        try create(library, script, scriptBytes, 0o600)
        try create(jobs, job, bytes, 0o644)
    }
}
