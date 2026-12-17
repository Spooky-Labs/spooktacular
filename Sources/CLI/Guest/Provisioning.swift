import Foundation

/// Runs guest setup operations through OpenSSH with credentials supplied separately from process arguments.
struct GuestShell {
    /// The SSH executable to launch.
    let executable: URL
    /// The guest shell that uses the host's system SSH client.
    static let system = GuestShell(executable: URL(fileURLWithPath: "/usr/bin/ssh"))

    /// Answers one OpenSSH askpass invocation using the private input pipe from the parent CLI.
    ///
    /// The password is never placed in the process environment or in an argument.
    static func answerPasswordRequest() throws {
        guard CommandLine.arguments.count == 2,
              ProcessInfo.processInfo.environment["SSH_ASKPASS_PROMPT"] == nil else {
            throw Failure("Unexpected SSH prompt.")
        }
        let password = try guestPassword(true)
        try FileHandle.standardOutput.write(contentsOf: Data((password + "\n").utf8))
    }

    /// Adds missing public keys to the guest user's authorized keys file.
    ///
    /// - Parameters:
    ///   - machine: The guest whose SSH alias will be trusted on first use.
    ///   - keys: Validated public keys without comments.
    ///   - password: The existing account password, passed through a private pipe.
    /// - Throws: A provisioning failure if the key set is empty, the host identity changes, or login or installation fails.
    func installKeys(_ machine: Machine, keys: [String], password: String) throws {
        guard !keys.isEmpty else { throw Failure("No SSH keys configured.") }
        let encoded = Data((keys.joined(separator: "\n") + "\n").utf8).base64EncodedString()
        let command = """
        set -e; umask 077; mkdir -p .ssh; chmod 700 .ssh; touch .ssh/authorized_keys; chmod 600 .ssh/authorized_keys
        echo '\(encoded)' | /usr/bin/base64 -D | while IFS= read -r key; do
          /usr/bin/grep -qxF -- "$key" .ssh/authorized_keys || printf '\\n%s\\n' "$key" >> .ssh/authorized_keys
        done
        """
        guard let cli = Bundle.main.executableURL else { throw Failure("Cannot locate spook for SSH authentication.") }
        let ssh = Process()
        ssh.environment = ProcessInfo.processInfo.environment.merging([
            "SSH_ASKPASS": cli.path, "SSH_ASKPASS_REQUIRE": "force", "SPOOK_SSH_ASKPASS": "1"
        ]) { _, value in value }
        // -n keeps the password pipe out of the remote command's standard input.
        ssh.arguments = ["-F", "/dev/null", "-n", "-T", "-o", "HostKeyAlias=\(machine.hostAlias)",
                         "-o", "StrictHostKeyChecking=accept-new", "-o", "PreferredAuthentications=password,keyboard-interactive",
                         "-o", "NumberOfPasswordPrompts=1", "-o", "ConnectTimeout=15",
                         "\(machine.user)@\(machine.ip)", command]
        try run(ssh, secrets: [password], timeout: 180,
                failure: "SSH key setup failed. Verify the host key for \(machine.hostAlias) and the guest password before retrying.")
    }

    /// Asks a running Mac to shut down without a TTY or a persistent sudo grant.
    func shutdown(_ machine: Machine, password: String) throws {
        let ssh = Process()
        ssh.arguments = ["-F", "/dev/null", "-T"] + Remote.arguments(machine) + [
            "\(machine.user)@\(machine.ip)", "/usr/bin/sudo -k -S -p '' /sbin/shutdown -h now"]
        try run(ssh, secrets: [password], timeout: 30,
                failure: "SSH shutdown failed. Verify the guest host key, SSH login and administrator password.",
                allowDisconnect: true)
    }

    /// Replaces copied server keys on a trusted Mac clone and records its new Ed25519 key.
    ///
    /// The initial session requires the template source's previously trusted host key and a
    /// working guest login key. Only use this with a trusted source, network and sibling VMs.
    func rotateKeys(_ machine: Machine, password: String) throws {
        try rotateKeys(machine, password: password, hosts: FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".ssh/known_hosts"))
    }

    /// Rotates stock macOS host keys and appends a pin without replacing any existing trust records.
    func rotateKeys(_ machine: Machine, password: String, hosts: URL) throws {
        guard machine.guest == .macos, let source = machine.templateInstanceID, let id = machine.instanceID,
              id != source, machine.mac.wholeMatch(of: #/([0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}/#) != nil else {
            throw Failure("Use a new clone of a prepared macOS template with a known source identity.")
        }
        let fd = open(hosts.path, O_WRONLY | O_APPEND | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw Failure("A writable ~/.ssh/known_hosts containing the trusted template source is required.") }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(), info.st_mode & S_IFMT == S_IFREG,
              info.st_mode & 0o022 == 0, flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            throw Failure("Check known_hosts ownership, permissions and concurrent updates.")
        }
        let lookup = Process()
        lookup.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keygen")
        lookup.arguments = ["-F", machine.hostAlias, "-f", hosts.path]
        lookup.standardOutput = FileHandle.nullDevice
        try lookup.run()
        lookup.waitUntilExit()
        guard lookup.terminationReason == .exit, lookup.terminationStatus == 1 else {
            throw Failure("This VM already has a trust record or known_hosts could not be checked. Refusing to replace it.")
        }
        // Generate every default key in a private directory before replacing any stock key.
        // A separate sshd instance handles each new connection on macOS.
        let script = """
        set -eu
        /sbin/ifconfig -a | /usr/bin/grep -Fiq 'ether \(machine.mac)' || exit 1
        umask 077
        stage=$(/usr/bin/mktemp -d /private/etc/ssh/.spook.XXXXXXXX)
        trap 'rm -rf "$stage"' EXIT
        mkdir -p "$stage/etc/ssh"
        /usr/bin/ssh-keygen -A -f "$stage" >/dev/null
        cd "$stage/etc/ssh"
        test -s ssh_host_ed25519_key.pub
        for key in /private/etc/ssh/ssh_host_*_key; do test -s "${key##*/}"; done
        for key in ssh_host_*_key; do mv -f "$key" "$key.pub" /private/etc/ssh/; done
        cat /private/etc/ssh/ssh_host_ed25519_key.pub
        """
        let ssh = Process()
        ssh.arguments = ["-F", "/dev/null", "-T", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=yes",
                         "-o", "UpdateHostKeys=no", "-o", "ConnectTimeout=15", "-o", "HostKeyAlias=spook-\(source.uuidString)",
                         "\(machine.user)@\(machine.ip)", Remote.shell(["/usr/bin/sudo", "-k", "-S", "-p", "", "/bin/sh", "-c", script])]
        let output = Pipe()
        try run(ssh, secrets: [password], timeout: 60,
                failure: "Clone key rotation failed. Verify the original host key, guest login key, MAC and sudo password.",
                output: output.fileHandleForWriting)
        try output.fileHandleForWriting.close()
        let data = try output.fileHandleForReading.readToEnd() ?? Data()
        let fields = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isWhitespace)
        guard fields.count >= 2, fields[0] == "ssh-ed25519",
              let key = Data(base64Encoded: String(fields[1])), key.count == 51,
              key.starts(with: Data([0,0,0,11]) + Data("ssh-ed25519".utf8) + Data([0,0,0,32])) else {
            throw Failure("Cannot verify the rotated public key. Check the guest before reconnecting.")
        }
        let line = "\n\(machine.hostAlias) ssh-ed25519 \(key.base64EncodedString())\n"
        try FileHandle(fileDescriptor: fd, closeOnDealloc: false).write(contentsOf: Data(line.utf8))
    }

    private func run(_ ssh: Process, secrets: [String], timeout: Int, failure: String, output: FileHandle = .nullDevice,
                     allowDisconnect: Bool = false) throws {
        guard secrets.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 1023 &&
            !$0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) }) else {
            throw Failure("SSH provisioning requires printable passwords up to 1023 bytes.")
        }
        let pipe = Pipe()
        try pipe.fileHandleForWriting.write(contentsOf: Data((secrets.joined(separator: "\n") + "\n").utf8))
        try pipe.fileHandleForWriting.close()
        ssh.executableURL = executable
        ssh.standardInput = pipe
        ssh.standardOutput = output
        ssh.standardError = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        ssh.terminationHandler = { _ in finished.signal() }
        try ssh.run()
        if finished.wait(timeout: .now() + .seconds(timeout)) == .timedOut {
            if ssh.isRunning { ssh.terminate() }
            throw Failure("SSH provisioning timed out. Check guest access before retrying.")
        }
        // A shutdown can close SSH before it returns a status. Only the daemon can confirm a stop.
        guard ssh.terminationReason == .exit,
              ssh.terminationStatus == 0 || (allowDisconnect && ssh.terminationStatus == 255) else { throw Failure(failure) }
    }

    // Additional accounts are ordinary guest users. Require a previously trusted
    // server and a working SSH key before sending either password to a guest.
    /// Creates a standard macOS account using an authenticated administrator session and two separate password lines.
    func addAccount(_ machine: Machine, user: String, adminPassword: String, newPassword: String) throws {
        guard machine.guest == .macos, machine.account?.remoteLogin != false,
              user.wholeMatch(of: #/[a-z][a-z0-9_-]{0,30}/#) != nil,
              user != machine.user, user != "root" else { throw Failure("Choose a new short macOS username.") }
        // Give sudo its own single line. It must never consume the new user's password on retry.
        let command = """
        set -e
        if /usr/bin/id \(user) >/dev/null 2>&1; then exit 10; fi
        IFS= read -r admin
        trap '/usr/bin/sudo -k' EXIT
        /usr/bin/sudo -k
        printf '%s\\n' "$admin" | /usr/bin/sudo -S -p '' -v
        unset admin
        /usr/bin/sudo -n /usr/sbin/sysadminctl -addUser \(user) -password -
        /usr/bin/id \(user)
        """
        let ssh = Process()
        ssh.arguments = ["-T", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=yes", "-o", "ConnectTimeout=15",
                         "-o", "HostKeyAlias=\(machine.hostAlias)", "\(machine.user)@\(machine.ip)", command]
        try run(ssh, secrets: [adminPassword, newPassword], timeout: 120,
                failure: "Account setup failed. Check guest access, sudo, username availability and password policy.")
    }

    // Standard input for the guest is an explicitly opened script, never the
    // host CLI's password stream. Require key-based login and a known server.
    /// Streams the local setup script to the guest's shell with error checking and strict host key verification.
    func runSetup(_ file: FileHandle, on machine: Machine) throws {
        try runSetup(file, on: machine, pinned: nil)
    }

    /// Pins a preinstalled Linux host key for this session only, without editing known_hosts.
    func runSetup(_ file: FileHandle, on machine: Machine, pinned: String?) throws {
        let hosts = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        var options = [String]()
        if let pinned {
            try Data("\(machine.hostAlias) \(pinned)\n".utf8).write(to: hosts, options: .withoutOverwriting)
            options = ["-F","/dev/null","-o","GlobalKnownHostsFile=/dev/null","-o","UserKnownHostsFile=\(hosts.path)"]
        }
        defer { if pinned != nil { try? FileManager.default.removeItem(at: hosts) } }
        let ssh = Process()
        ssh.executableURL = executable
        ssh.arguments = options + ["-T", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=yes",
                         "-o", "HostKeyAlias=\(machine.hostAlias)", "\(machine.user)@\(machine.ip)", "/bin/sh", "-se"]
        ssh.standardInput = file
        ssh.standardOutput = FileHandle.standardError
        try ssh.run()
        ssh.waitUntilExit()
        guard ssh.terminationStatus == 0 else {
            throw Failure("Setup exited with status \(ssh.terminationStatus). Check SSH access and guest output. The VM has been left running.")
        }
    }
}
