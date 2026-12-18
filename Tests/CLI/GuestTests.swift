import Foundation
import Testing
@testable import SpookCore

@Suite("Guest setup and SSH", .tags(.guestSSH), .timeLimit(.minutes(1)))
struct GuestTests {
    // A throwaway SSH executable checks OpenSSH's input, runs the actual
    // authorized_keys command in a private directory and never invokes sudo.
    @Test func trustedAdminTransport() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: folder) }
        let hosts = folder.appendingPathComponent("known_hosts")
        let executable = folder.appendingPathComponent("ssh")
        var machine = sample()
        let source = UUID()
        machine.instanceID = UUID()
        machine.templateInstanceID = source
        let fake = #"""
        #!/bin/bash
        set -eu
        [[ "$*" == *StrictHostKeyChecking=yes* && "$*" == *BatchMode=yes* && "$*" != *fixture-secret* ]]
        IFS= read -r secret
        [[ "$secret" == fixture-secret ]] || exit 1
        case "$*" in
          *shutdown*) [[ "$*" == *"sudo -k -S"* ]] ;;
          *ssh-keygen*)
            [[ "$*" == *"HostKeyAlias=spook-\#(source.uuidString)"* && "$*" == *"ether \#(machine.mac)"* ]] || exit 1
            cd "$(dirname "$0")"
            mkdir -p etc/ssh
            /usr/bin/ssh-keygen -A -f "$PWD" >/dev/null
            cat etc/ssh/ssh_host_ed25519_key.pub ;;
          *) exit 1 ;;
        esac
        """#
        try Data(fake.utf8).write(to: executable)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        try Data("# untouched\n".utf8).write(to: hosts)
        let guest = GuestShell(executable: executable)
        try guest.shutdown(machine, password: "fixture-secret")
        #expect(throws: Failure.self) { try guest.shutdown(machine, password: "wrong") }
        #expect(throws: Failure.self) { try guest.rotateKeys(machine, password: "wrong", hosts: hosts) }
        #expect(try String(contentsOf: hosts, encoding: .utf8) == "# untouched\n")
        try guest.rotateKeys(machine, password: "fixture-secret", hosts: hosts)
        let result = try String(contentsOf: hosts, encoding: .utf8)
        #expect(result.hasPrefix("# untouched\n\n\(machine.hostAlias) ssh-ed25519 "))
        #expect(!result.contains("PRIVATE"))
        #expect(throws: Failure.self) { try guest.rotateKeys(machine, password: "fixture-secret", hosts: hosts) }
        #expect(try String(contentsOf: hosts, encoding: .utf8) == result)
    }

    @Test func unattendedProvisioning() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("test shell \(UUID())")
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: folder) }
        let executable = folder.appendingPathComponent("ssh")
        let mock = #"""
        #!/bin/bash
        set -eu
        cd "$(dirname "$0")"
        [[ "$*" != *fixture-secret* && "$*" != *second-secret* ]] || exit 9
        if /usr/bin/env | grep -qE 'fixture-secret|second-secret'; then exit 9; fi
        case "$1" in
          -F)
            [[ "$*" == *StrictHostKeyChecking=accept-new* ]]
            [[ "$*" == *HostKeyAlias=spook-11111111-1111-1111-1111-111111111111* ]]
            [[ "$*" == *" -n -T "* ]]
            [[ "$SSH_ASKPASS_REQUIRE" == force && "$SPOOK_SSH_ASKPASS" == 1 ]]
            [[ -x "$SSH_ASKPASS" ]]
            IFS= read -r secret
            [[ "$secret" == fixture-secret ]]
            /bin/sh -c "${!#}" ;;
          -T)
            [[ "$*" == *StrictHostKeyChecking=yes* ]]
            [[ "$*" == *BatchMode=yes* ]]
            if [[ "$*" == *'-addUser tester -password -'* ]]; then
                [[ "$*" == *'sudo -S'* ]]
                command=$(printf '%s' "${!#}" | sed 's|/usr/bin/sudo|mock_sudo|g; s|/usr/bin/id|mock_id|g; s|/usr/sbin/sysadminctl|mock_account|g')
                [[ "$command" != *'/usr/'* ]] || exit 9
                /bin/zsh -f -c '
                    mock_id() { [[ -f created ]]; }
                    mock_sudo() {
                        case "$1" in
                            -k) return 0 ;;
                            -S)
                                IFS= read -r adminLine
                                [[ "$adminLine" == fixture-secret ]] || return 1
                                if IFS= read -r extra; then return 1; fi
                                return 0 ;;
                            -n)
                                [[ "$2" == mock_account ]] || return 1
                                IFS= read -r userLine
                                [[ "$userLine" == second-secret ]] || return 1
                                touch created ;;
                            *) return 1 ;;
                        esac
                    }
                '"$command"
            else
                /bin/sh -se
            fi ;;
          *) exit 1 ;;
        esac
        """#
        try Data(mock.utf8).write(to: executable)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let shell = GuestShell(executable: executable)
        var machine = sample()
        let key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
        let pub = folder.appendingPathComponent("example.pub")
        try Data("\(key) test-comment\n".utf8).write(to: pub)
        #expect(try publicKey(pub.path) == key)
        machine.instanceID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")
        for _ in 1...2 { try shell.installKeys(machine, keys: [key], password: "fixture-secret") }
        let authorized = folder.appendingPathComponent(".ssh/authorized_keys")
        let text = try String(contentsOf: authorized, encoding: .utf8)
        #expect(text.split(separator: "\n").map(String.init) == [key])
        #expect(throws: Failure.self) {
            try shell.addAccount(machine, user: "tester", adminPassword: "wrong", newPassword: "second-secret")
        }
        #expect(!fm.fileExists(atPath: folder.appendingPathComponent("created").path))
        try shell.addAccount(machine, user: "tester", adminPassword: "fixture-secret", newPassword: "second-secret")
        #expect(fm.fileExists(atPath: folder.appendingPathComponent("created").path))
        #expect(throws: Failure.self) {
            try shell.addAccount(machine, user: "root", adminPassword: "x", newPassword: "y")
        }
        let attributes = try fm.attributesOfItem(atPath: authorized.path)
        #expect(attributes[.posixPermissions] as? Int == 0o600)
        for code in [0, 13] {
            let file = folder.appendingPathComponent("setup")
            try Data("exit \(code)\n".utf8).write(to: file)
            let input = try FileHandle(forReadingFrom: file)
            defer { try? input.close() }
            if code == 0 { try shell.runSetup(input, on: machine) }
            else { #expect(throws: Failure.self) { try shell.runSetup(input, on: machine) } }
        }
    }

    @Test(arguments: ["empty", "newline", "oversized"])
    func invalidPasswordFailsBeforeLaunchingSSH(_ kind: String) throws {
        let password = switch kind {
        case "empty": ""
        case "newline": "one\ntwo"
        default: String(repeating: "a", count: 1024)
        }
        let shell = GuestShell(executable: URL(fileURLWithPath: "/nonexistent/ssh"))
        let failure = try #require(throws: Failure.self) {
            try shell.installKeys(sample(), keys: ["fixture"], password: password)
        }
        #expect(failure.localizedDescription.contains("printable passwords"))
    }

    @Test(arguments: ["", "-----BEGIN OPENSSH PRIVATE KEY-----", "ssh-rsa !", "ssh-ed25519 aa\nother key"])
    func rejectNonPublicKeys(_ contents: String) throws {
        let file = try temporaryFile(contents)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(throws: Failure.self) { try publicKey(file.path) }
    }
}
