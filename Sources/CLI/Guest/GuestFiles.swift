import Foundation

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

/// The CLI keeps user data out of command arguments, service logs and machine records.
enum GuestScript {
    /// Maximum accepted script length in bytes.
    static let limit = 1024 * 1024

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
}
