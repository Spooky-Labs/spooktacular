import Foundation

func password() throws -> String {
    func readSecret(_ prompt: String) throws -> String {
        var buffer = [CChar](repeating: 0, count: 1024)
        defer { buffer.withUnsafeMutableBytes { _ = memset_s($0.baseAddress, $0.count, 0, $0.count) } }
        guard readpassphrase(prompt, &buffer, buffer.count, RPP_REQUIRE_TTY) != nil, buffer[0] != 0 else {
            throw Failure("First boot needs a nonempty guest password and an interactive terminal.")
        }
        return String(cString: buffer)
    }
    let secret = try readSecret("New guest password: ")
    guard try readSecret("Confirm guest password: ") == secret else { throw Failure("Passwords differ.") }
    return secret
}

func guestPassword(_ piped: Bool) throws -> String {
    if !piped { return try password() }
    guard isatty(STDIN_FILENO) == 0, let secret = readLine(), !secret.isEmpty, !secret.contains("\0"),
          !secret.contains("\r"), secret.utf8.count <= 1023 else {
        throw Failure("Pipe one nonempty guest password of up to 1023 bytes on standard input.")
    }
    return secret
}

func publicKey(_ path: String) throws -> String {
    let line = try String(contentsOfFile: path, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    let parts = line.split(separator: " ")
    guard !line.contains(where: { $0.isNewline }), parts.count >= 2,
          ["ssh-ed25519", "ssh-rsa", "ecdsa-sha2-nistp256", "ecdsa-sha2-nistp384", "ecdsa-sha2-nistp521"].contains(parts[0]),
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
