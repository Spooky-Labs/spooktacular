import Foundation
import Testing
import vmnet
@testable import SpookCore

@Suite("Guest setup and SSH")
struct GuestTests {
    // A throwaway SSH executable simulates the prompts, runs the actual
    // authorized_keys command in a private directory and never invokes sudo.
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
        [[ "$*" != *fixture-secret* ]] || exit 9
        case "$1" in
          -F)
            [[ "$*" == *StrictHostKeyChecking=accept-new* ]]
            stty -echo
            printf 'Password: '
            read -r secret
            [[ "$secret" == fixture-secret ]]
            /bin/sh -c "${!#}" ;;
          -tt)
            [[ "$*" == *StrictHostKeyChecking=yes* ]]
            [[ "$*" == *'-addUser tester -password -'* ]]
            stty -echo
            printf SPOOK_ADMIN_PROMPT
            read -r admin
            [[ "$admin" == fixture-secret ]]
            printf 'User password: '
            read -r user
            [[ "$user" == second-secret ]] ;;
          -T)
            [[ "$*" == *BatchMode=yes* ]]
            [[ "$*" == *StrictHostKeyChecking=yes* ]]
            /bin/sh -se ;;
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
        machine.account = Account(remoteLogin: true, autoLogin: false, keys: [key])
        for _ in 1...2 { try shell.installKeys(machine, password: "fixture-secret") }
        let authorized = folder.appendingPathComponent(".ssh/authorized_keys")
        let text = try String(contentsOf: authorized, encoding: .utf8)
        #expect(text.split(separator: "\n").map(String.init) == [key])
        try shell.addAccount(machine, user: "tester", adminPassword: "fixture-secret", newPassword: "second-secret")
        #expect(throws: Failure.self) {
            try shell.addAccount(machine, user: "root", adminPassword: "x", newPassword: "y")
        }
        for code in [0, 13] {
            let file = folder.appendingPathComponent("setup")
            try Data("exit \(code)\n".utf8).write(to: file)
            let input = try FileHandle(forReadingFrom: file)
            defer { try? input.close() }
            if code == 0 { try shell.runSetup(input, on: machine) }
            else { #expect(throws: Failure.self) { try shell.runSetup(input, on: machine) } }
        }
    }

    @Test(arguments: ["", "-----BEGIN OPENSSH PRIVATE KEY-----", "ssh-rsa !", "ssh-ed25519 aa\nother key"])
    func rejectNonPublicKeys(_ contents: String) throws {
        let file = try temporaryFile(contents)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(throws: Failure.self) { try publicKey(file.path) }
    }
}

@Suite("Guest network selection")
struct NetworkTests {
    @Test(arguments: [
        ("192.168/16", "172.30.64"), ("192.168.64/23", "192.168.66"),
        ("192.168.64.10/32", "192.168.65"), ("default", "192.168.64"),
        ("0/1", "192.168.64"), ("128/1", "192.168.64")
    ])
    func routeOverlap(route: String, subnet: String) throws {
        #expect(try Network.allocate(excluding: [], destinations: [route]) == subnet)
    }

    @Test func retriesOnlyConflicts() throws {
        var machine = sample()
        var attempts = [String]()
        let selected = try Network.reserve(&machine, excluding: ["192.168.65"], destinations: []) { vm in
            attempts.append(vm.subnet)
            if attempts.count == 1 {
                throw Network.ReservationFailure(subnet: vm.subnet, code: vmnet_return_t.VMNET_FAILURE.rawValue)
            }
            return vm.subnet
        }
        #expect(attempts == ["192.168.64", "192.168.66"])
        #expect(selected == machine.subnet)
        #expect(throws: Failure.self) {
            try Network.reserve(&machine, excluding: [], destinations: []) { _ -> Bool in throw Failure("bad configuration") }
        }
        #expect(machine.subnet == selected)
        #expect(throws: Failure.self) {
            try Network.allocate(excluding: [], destinations: ["192.168/16", "172.30/16", "10/8"])
        }
    }
}
