import Foundation
import Testing
@testable import SpookCore

@Suite("First-boot guest scripts")
struct UserDataTests {
    private func withRoot(_ test: (URL, Int32, dev_t) throws -> Void) throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root.appendingPathComponent("Library/LaunchDaemons"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let fd = open(root.path, O_RDONLY | O_DIRECTORY)
        try #require(fd >= 0)
        defer { close(fd) }
        var info = stat()
        try #require(fstat(fd, &info) == 0)
        try test(root, fd, info.st_dev)
    }

    @Test func invalidInput() throws {
        try withRoot { root, _, _ in
            let path = root.appendingPathComponent("setup script")
            for bytes in [Data(), Data([0]), Data([0xff]), Data(repeating: 65, count: GuestScript.limit + 1)] {
                try bytes.write(to: path)
                #expect(throws: Failure.self) { try GuestScript.read(path.path) }
            }
            #expect(throws: Failure.self) { try GuestScript.read(root.path) }
            let limit = Data(repeating: 65, count: GuestScript.limit)
            try limit.write(to: path)
            let actual = try GuestScript.read(path.path)
            #expect(actual == limit)
            var cli = testCLI()
            #expect(throws: Failure.self) {
                try cli.run(["create", "demo", "--os", "linux", "--user-data", path.path, "--dry-run"])
            }
        }
    }

    @Test(arguments: [0, 42])
    func guestJob(status: Int32) throws {
        try withRoot { root, fd, device in
            let script = root.appendingPathComponent("Library/\(GuestScript.script)")
            let job = root.appendingPathComponent("Library/LaunchDaemons/\(GuestScript.job)")
            let bytes = Data("echo started >> ./runs\nexit \(status)\n".utf8)
            try GuestScript.writeGuestFiles(root: fd, device: device, owner: geteuid(), group: getegid(),
                                      user: "builder", scriptBytes: bytes)
            #expect(try Data(contentsOf: script) == bytes)
            for (url, expected) in [(script, 0o600), (job, 0o644)] {
                let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
                #expect(attributes[.posixPermissions] as? Int == expected)
            }
            let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: job), format: nil)
            let values = try #require(plist as? [String: Any])
            #expect(values["RunAtLoad"] as? Bool == true)
            let args = try #require(values["ProgramArguments"] as? [String])
            try #require(args.count == 5 && args[0] == "/bin/bash" && args[1] == "-c" && args[4] == "builder")
            // Exercise the generated job with only a disposable filesystem and a simulated VM/account.
            let sandbox = args[2]
                .replacingOccurrences(of: #"test "$(/usr/sbin/sysctl -n kern.hv_vmm_present)" = 1"#, with: "true")
                .replacingOccurrences(of: #""/Users/$1""#, with: ".")
                .replacingOccurrences(of: "/private/var/db/com.spooktacular.user-data", with: "./claim")
                .replacingOccurrences(of: "/Library/", with: "./Library/")
            try #require(!sandbox.contains(" /Library/") && !sandbox.contains("/private/") && !sandbox.contains("/Users/"))
            for expected in [status, 73] {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/bin/bash")
                p.arguments = ["-c", sandbox, args[3], NSUserName()]
                p.currentDirectoryURL = root
                p.standardError = FileHandle.nullDevice
                try p.run()
                p.waitUntilExit()
                #expect(p.terminationStatus == expected)
                #expect(!FileManager.default.fileExists(atPath: script.path))
                #expect(!FileManager.default.fileExists(atPath: job.path))
                #expect(try String(contentsOf: root.appendingPathComponent("runs"), encoding: .utf8) == "started\n")
                #expect(try String(contentsOf: root.appendingPathComponent("claim/exit-code"), encoding: .utf8) == "\(status)\n")
            }
        }
    }

    private var publicKey: String {
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
    }

    @Test(arguments: [false, true])
    func offlineKeysAlongsideOptionalScript(_ includeScript: Bool) throws {
        try withRoot { root, fd, device in
            let ssh = root.appendingPathComponent("private/etc/ssh")
            let config = ssh.appendingPathComponent("sshd_config.d/50-spooktacular.conf")
            let keys = ssh.appendingPathComponent("spooktacular/authorized_keys/builder")
            let fm = FileManager.default
            try fm.createDirectory(at: config.deletingLastPathComponent(), withIntermediateDirectories: true)
            let payload = GuestFiles(script: includeScript ? Data("true".utf8) : nil, keys: [publicKey])
            let files = try JSONDecoder().decode(GuestFiles.self, from: JSONEncoder().encode(payload))
            try GuestScript.writeGuestFiles(root: fd, device: device, owner: geteuid(), group: getegid(),
                                      user: "builder", scriptBytes: files.script, keys: files.keys)
            #expect(try String(contentsOf: keys, encoding: .utf8) == publicKey + "\n")
            #expect(try String(contentsOf: config, encoding: .utf8) ==
                    "AuthorizedKeysFile .ssh/authorized_keys /etc/ssh/spooktacular/authorized_keys/%u\n")
            for url in [config, keys, keys.deletingLastPathComponent()] {
                var s = stat()
                try #require(lstat(url.path, &s) == 0)
                #expect(s.st_uid == geteuid() && s.st_gid == getegid())
                #expect(s.st_mode & 0o777 == (url == keys || url == config ? 0o644 : 0o755))
            }
            #expect(fm.fileExists(atPath: root.appendingPathComponent("Library/LaunchDaemons/\(GuestScript.job)").path) == includeScript)
            #expect(!fm.fileExists(atPath: root.appendingPathComponent("Users").path))
        }
    }

    @Test(arguments: ["symlink", "existing", "writable", "invalidUser", "injectedLine"])
    func offlineKeysFailClosed(_ scenario: String) throws {
        try withRoot { root, fd, device in
            let ssh = root.appendingPathComponent("private/etc/ssh")
            let configs = ssh.appendingPathComponent("sshd_config.d")
            let config = configs.appendingPathComponent("50-spooktacular.conf")
            let fm = FileManager.default
            try fm.createDirectory(at: ssh, withIntermediateDirectories: true)
            if scenario == "symlink" {
                try fm.createSymbolicLink(at: configs, withDestinationURL: root)
            } else {
                try fm.createDirectory(at: configs, withIntermediateDirectories: false)
            }
            if scenario == "writable" { try #require(chmod(ssh.path, 0o777) == 0) }
            if scenario == "existing" { try Data("keep".utf8).write(to: config) }
            let user = scenario == "invalidUser" ? "../root" : "builder"
            let record = scenario == "injectedLine" ? publicKey + "\n" + publicKey : publicKey
            #expect(throws: Failure.self) {
                try GuestScript.writeGuestFiles(root: fd, device: device, owner: geteuid(), group: getegid(),
                                          user: user, scriptBytes: nil, keys: [record])
            }
            if scenario == "existing" { #expect(try Data(contentsOf: config) == Data("keep".utf8)) }
            else { #expect(!fm.fileExists(atPath: config.path)) }
        }
    }

    @Test func refusesRedirection() throws {
        try withRoot { root, fd, device in
            let victim = root.appendingPathComponent("original")
            let script = root.appendingPathComponent("Library/\(GuestScript.script)")
            try Data("original".utf8).write(to: victim)
            try FileManager.default.createSymbolicLink(at: script, withDestinationURL: victim)
            #expect(throws: Failure.self) {
                try GuestScript.writeGuestFiles(root: fd, device: device, owner: geteuid(), group: getegid(),
                                          user: "builder", scriptBytes: Data("exit 1".utf8))
            }
            #expect(try String(contentsOf: victim, encoding: .utf8) == "original")
            #expect(throws: Failure.self) { try GuestScript.launchJob(user: "no; exit 0") }
        }
    }

    @Test func diskutilMountStates() {
        let device = "disk5s2"
        #expect(GuestPreparation.unmounted(["DeviceIdentifier": device], device: device))
        #expect(GuestPreparation.unmounted(["DeviceIdentifier": device, "MountPoint": ""], device: device))
        #expect(!GuestPreparation.unmounted(["DeviceIdentifier": device, "MountPoint": "/Volumes/Data"], device: device))
        #expect(!GuestPreparation.unmounted(["DeviceIdentifier": device, "Mounted": true], device: device))
        #expect(!GuestPreparation.unmounted(["DeviceIdentifier": "disk2s1"], device: device))
    }

    @Test func isolatedAPFSVolume() throws {
        typealias Row = GuestPreparation.Row
        let system: Row = ["Roles": ["System"], "DeviceIdentifier": "disk5s1"]
        let data: Row = ["Roles": ["Data"], "DeviceIdentifier": "disk5s2"]
        func container(_ store: String, _ volumes: [Row]) -> Row {
            ["ContainerReference": "disk5", "PhysicalStores": [["DeviceIdentifier": store]], "Volumes": volumes]
        }
        let other = container("disk1s2", [system, data])
        let guest = container("disk4s2", [system, data])
        let selected = try GuestPreparation.select([other, guest], stores: ["disk4s2"])
        #expect(selected.data == "disk5s2")
        try GuestPreparation.verifyGroup([["Volumes": [data, system]]], system: selected.system, data: selected.data)
        #expect(throws: Failure.self) {
            try GuestPreparation.verifyGroup([["Volumes": [data]], ["Volumes": [system]]], system: selected.system, data: selected.data)
        }
        var locked = data
        locked["Locked"] = true
        for invalid in [[system], [system, data, data], [system, locked]] {
            #expect(throws: Failure.self) {
                try GuestPreparation.select([other, container("disk4s2", invalid)], stores: ["disk4s2"])
            }
        }
    }
}
