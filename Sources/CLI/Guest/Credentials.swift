import Foundation

/// OpenSSH key algorithms accepted for guest access.
let supportedKeyTypes: Set<Substring> = ["ssh-ed25519", "ssh-rsa", "ecdsa-sha2-nistp256", "ecdsa-sha2-nistp384", "ecdsa-sha2-nistp521"]

/// Reads and confirms a nonempty guest password from the controlling terminal without echoing it.
func password() throws -> String {
    func readSecret(_ prompt: String) throws -> String {
        var buffer = [CChar](repeating: 0, count: 1024)
        defer { buffer.withUnsafeMutableBytes { _ = memset_s($0.baseAddress, $0.count, 0, $0.count) } }
        guard readpassphrase(prompt, &buffer, buffer.count, RPP_REQUIRE_TTY) != nil, buffer[0] != 0 else {
            throw Failure("Enter a nonempty guest password in an interactive terminal or use --password-stdin.")
        }
        return buffer.withUnsafeBytes { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
    let secret = try readSecret("Guest password: ")
    guard try readSecret("Confirm guest password: ") == secret else { throw Failure("Passwords differ.") }
    return secret
}

/// Reads one nonempty password of at most 1,023 bytes from a pipe, or prompts in a terminal.
///
/// - Throws: An input error if piped mode receives a terminal or malformed input.
func guestPassword(_ piped: Bool) throws -> String {
    if !piped { return try password() }
    guard isatty(STDIN_FILENO) == 0, let secret = readLine(), !secret.isEmpty, !secret.contains("\0"),
          !secret.contains("\r"), secret.utf8.count <= 1023 else {
        throw Failure("Pipe one nonempty guest password of up to 1023 bytes on standard input.")
    }
    return secret
}

/// Validates a single OpenSSH public key file with ssh-keygen and returns its algorithm and data without the comment.
func publicKey(_ path: String) throws -> String {
    let line = try String(contentsOfFile: path, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    let parts = line.split(separator: " ")
    guard !line.contains(where: { $0.isNewline }), parts.count >= 2,
          supportedKeyTypes.contains(parts[0]),
          Data(base64Encoded: String(parts[1])) != nil else { throw Failure("Supply one OpenSSH public key per file.") }
    let check = Process()
    check.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keygen")
    check.arguments = ["-l", "-f", path]
    check.standardInput = FileHandle.nullDevice
    check.standardOutput = FileHandle.nullDevice
    try check.run()
    check.waitUntilExit()
    guard check.terminationStatus == 0 else { throw Failure("Invalid SSH public key.") }
    return parts.prefix(2).joined(separator: " ")
}

/// Decode the SSH wire representation of an Ed25519 public key. Its format does not establish trust.
func ed25519PublicKey(_ encoded: Substring) -> Data? {
    let prefix = Data([0, 0, 0, 11]) + Data("ssh-ed25519".utf8) + Data([0, 0, 0, 32])
    guard let key = Data(base64Encoded: String(encoded)), key.count == prefix.count + 32,
          key.starts(with: prefix) else { return nil }
    return key
}
