import Foundation

struct GuestShell {
    let executable: URL
    static let system = GuestShell(executable: URL(fileURLWithPath: "/usr/bin/ssh"))

    // Only the public keys go in the remote command. Pass the first-boot
    // password through a private pipe and answer a single OpenSSH prompt.
    func installKeys(_ machine: Machine, password: String) throws {
        guard let keys = machine.account?.keys, !keys.isEmpty else { throw Failure("No SSH keys configured.") }
        let encoded = Data((keys.joined(separator: "\n") + "\n").utf8).base64EncodedString()
        let command = """
        set -e; umask 077; mkdir -p .ssh; chmod 700 .ssh; touch .ssh/authorized_keys; chmod 600 .ssh/authorized_keys
        echo '\(encoded)' | /usr/bin/base64 -D | while IFS= read -r key; do
          /usr/bin/grep -qxF -- "$key" .ssh/authorized_keys || printf '\\n%s\\n' "$key" >> .ssh/authorized_keys
        done
        """
        let script = #"""
        log_user 0
        set timeout 180
        set secret [gets stdin]
        spawn -noecho $env(SPOOK_SSH_EXECUTABLE) -F /dev/null -T -o HostKeyAlias=\#(machine.hostAlias) -o StrictHostKeyChecking=accept-new -o PreferredAuthentications=password,keyboard-interactive -o NumberOfPasswordPrompts=1 \#(machine.user)@\#(machine.ip) {\#(command)}
        expect {
            -nocase -re {password: *$} { send -- "$secret\r"; unset secret }
            timeout { exit 2 }
            eof { exit 3 }
        }
        expect {
            timeout { exit 4 }
            eof { exit [lindex [wait] 3] }
        }
        """#
        try runPrompt(script, secrets: [password],
                      failure: "SSH key setup failed. Check the host identity and retry spook provision \(machine.name) --password-stdin.")
    }

    private func runPrompt(_ script: String, secrets: [String], failure: String) throws {
        guard secrets.allSatisfy({ !$0.isEmpty && !$0.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) }) else {
            throw Failure("Interactive SSH provisioning requires printable passwords.")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/expect")
        var environment = ProcessInfo.processInfo.environment
        environment["SPOOK_SSH_EXECUTABLE"] = executable.path
        process.environment = environment
        process.arguments = ["-c", script]
        let input = Pipe()
        process.standardInput = input
        try process.run()
        try input.fileHandleForWriting.write(contentsOf: Data((secrets.joined(separator: "\n") + "\n").utf8))
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure(failure) }
    }

    // Additional accounts are ordinary guest users. Require a previously trusted
    // server and a working SSH key before sending either password to a guest.
    func addAccount(_ machine: Machine, user: String, adminPassword: String, newPassword: String) throws {
        guard machine.guest == .macos, machine.account?.remoteLogin != false,
              user.wholeMatch(of: #/[a-z][a-z0-9_-]{0,30}/#) != nil,
              user != machine.user, user != "root" else { throw Failure("Choose a new short macOS username.") }
        let script = #"""
        log_user 0
        set timeout 120
        set admin [gets stdin]
        set secret [gets stdin]
        spawn -noecho $env(SPOOK_SSH_EXECUTABLE) -tt -o BatchMode=yes -o StrictHostKeyChecking=yes -o HostKeyAlias=\#(machine.hostAlias) \#(machine.user)@\#(machine.ip) {if /usr/bin/id \#(user) >/dev/null 2>&1; then exit 10; fi; /usr/bin/sudo -k -p SPOOK_ADMIN_PROMPT /usr/sbin/sysadminctl -addUser \#(user) -password - && /usr/bin/id \#(user)}
        expect {
            -exact SPOOK_ADMIN_PROMPT {
                if {![info exists admin]} {exit 5}
                send -- "$admin\r"
                unset admin
                exp_continue
            }
            -nocase -re {(user password|new password|enter password for \#(user) *|password): *$} { send -- "$secret\r"; unset secret }
            timeout {exit 2}
            eof {exit 3}
        }
        expect {
            timeout {exit 4}
            eof {exit [lindex [wait] 3]}
        }
        """#
        try runPrompt(script, secrets: [adminPassword, newPassword],
                      failure: "Account setup failed. Check guest access, sudo, username availability and password policy.")
    }

    // Standard input for the guest is an explicitly opened script, never the
    // host CLI's password stream. Require key-based login and a known server.
    func runSetup(_ file: FileHandle, on machine: Machine) throws {
        let ssh = Process()
        ssh.executableURL = executable
        ssh.arguments = ["-T", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=yes",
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
