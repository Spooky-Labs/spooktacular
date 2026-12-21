import Foundation
import Testing
import CryptoKit
@testable import SpookCore

@Suite("Environments")
struct EnvironmentTests {
    let example = Environment(schema: 1, name: "base", os: .macos, install: ["echo install"], check: ["echo check"])

    @Test func schemaParity() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Environments/tests/validation.json"))
        let cases = try #require(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        #expect(!cases.isEmpty)
        for item in cases {
            let label = try #require(item["label"] as? String)
            let input = try #require(item["input"])
            let json = try JSONSerialization.data(withJSONObject: input)
            for local in [true, false] {
                let expected = try #require(item[local ? "local" : "portable"] as? Bool)
                let accepted = (try? Environment.decode(json, local: local)) != nil
                #expect(accepted == expected, "\(label), local = \(local)")
            }
        }
    }

    @Test func diagnosticPaths() throws {
        let valid = try #require(JSONSerialization.jsonObject(with: example.bytes()) as? [String: Any])
        let cases: [(String, Any?, String)] = [
            ("$schema", "unused", "Unknown environment field \"$schema\""),
            ("schema", 2, "Expected the integer 1"),
            ("name", "Invalid", "Invalid environment field \"name\""),
            ("os", "other", "Expected \"macos\" or \"linux\""),
            ("from", false, "Expected a parent path"),
            ("install", [], "Expected a nonempty array"),
            ("install", ["true", 42] as [Any], "\"install[1]\""),
            ("check", ["true", " \t"], "\"check[1]\""),
            ("check", ["do-not-print\0"], "\"check[0]\""),
            ("check", NSNull(), "Invalid environment field \"check\""),
            ("check", nil, "Missing required environment field \"check\"")
        ]
        for (field, replacement, message) in cases {
            var input = valid
            input[field] = replacement
            let data = try JSONSerialization.data(withJSONObject: input)
            let failure = try #require(throws: Failure.self) { try Environment.decode(data) }
            #expect(failure.localizedDescription.contains(message))
            #expect(!failure.localizedDescription.contains("do-not-print"))
        }
    }

    @Test func documentDiagnostics() throws {
        for (data, hint) in [(Data(repeating: 32, count: 1_048_577), "exceeds 1 MiB"),
                             (Data("{".utf8), "Malformed environment JSON"),
                             (Data("[]".utf8), "Expected a JSON object")] {
            let failure = try #require(throws: Failure.self) { try Environment.decode(data) }
            #expect(failure.localizedDescription.contains(hint))
        }
        let key = "extra\n\u{1b}[2J" + String(repeating: "x", count: 1024)
        let data = try JSONSerialization.data(withJSONObject: [key: "hidden", "zzz": "hidden"])
        let error = try #require(throws: Failure.self) { try Environment.decode(data) }
        let message = error.localizedDescription
        #expect(message.contains("extra"))
        #expect(!message.contains("hidden"))
        #expect(!message.contains("\n") && !message.contains("\u{1b}"))
        #expect(message.count < 200)
    }

    @Test func buildFlattensParentBeforeChild() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let base = root.appendingPathComponent("base.json")
        let child = root.appendingPathComponent("child.json")
        let output = root.appendingPathComponent("output.json")
        try example.bytes().write(to: base)
        let leaf = Environment(schema: 1, name: "leaf", os: .macos, from: "base.json", install: ["echo child"], check: ["echo done"])
        try JSONEncoder().encode(leaf).write(to: child)
        var cli = testCLI()
        cli.output = { _ in }
        try cli.run(["environment","build",child.path,"--output",output.path])
        let built = try Environment.decode(Data(contentsOf: output))
        #expect(built.from == nil)
        #expect(built.install == ["echo install", "echo child"])
        #expect(built.check == ["echo check", "echo done"])

        let previous = Data("existing contents".utf8)
        try previous.write(to: output)
        let error = try #require(throws: CocoaError.self) {
            try cli.run(["environment", "build", child.path, "--output", output.path])
        }
        #expect(error.code == .fileWriteFileExists)
        #expect(try Data(contentsOf: output) == previous)
    }

    @Test func rejectsCyclicAndUnresolvedRecipes() throws {
        let path = try temporaryFile("")
        defer { try? FileManager.default.removeItem(at: path) }
        let leaf = Environment(schema: 1, name: "leaf", os: .macos, from: path.lastPathComponent,
                               install: ["true"], check: ["true"])
        try JSONEncoder().encode(leaf).write(to: path)
        let cycle = try #require(throws: Failure.self) { try Environment.load(path.path) }
        #expect(cycle.localizedDescription.contains("distinct ancestors"))
        let portable = try #require(throws: Failure.self) { try Environment.decode(JSONEncoder().encode(leaf)) }
        #expect(portable.localizedDescription.contains("Portable environments"))
    }

    @Test func validatesDigestBeforeAcceptingAnOtherwiseValidRecipe() throws {
        let bytes = try example.bytes()
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let manifest = Data("""
        {"schemaVersion":2,"mediaType":"application/vnd.oci.image.manifest.v1+json","artifactType":"\(Registry.type)",
         "layers":[{"mediaType":"\(Registry.type)+json","digest":"sha256:\(digest)","size":\(bytes.count)}]}
        """.utf8)
        #expect(try Registry.validate(bytes, manifest: manifest).name == "base")
        var substitute = example
        substitute.install = ["echo altered"]
        let changed = try substitute.bytes()
        try #require(changed.count == bytes.count)
        try #require(try Environment.decode(changed).install == ["echo altered"])
        let mismatch = try #require(throws: Failure.self) { try Registry.validate(changed, manifest: manifest) }
        #expect(mismatch.localizedDescription == "Environment digest mismatch.")
        #expect(throws: Failure.self) { try Registry.layer(Data("{}".utf8)) }
    }

    @Test(arguments: ["--output=x", "../x:t", "host/image", "host/name@sha256:incomplete", "https://example.com/name:1"])
    func rejectsInvalidReference(_ invalid: String) {
        #expect(throws: Failure.self) { try Registry(invalid) }
    }

    @Test(arguments: ["root", "bad name", "-n"])
    func rejectsUnsafeRecipeAccount(_ user: String) throws {
        let error = try #require(throws: Failure.self) { try example.firstBootScript(user: user) }
        #expect(error.code == 2)
        #expect(error.localizedDescription.contains("non-root"))
    }

    @Test("Unattended recipes require a password source before creation")
    func missingPassword() throws {
        let path = try temporaryFile(String(decoding: example.bytes(), as: UTF8.self))
        defer { try? FileManager.default.removeItem(at: path) }
        var cli = testCLI()
        let error = try #require(throws: Failure.self) {
            try cli.run(["environment", "run", path.path, "--name", "dev", "--no-input"])
        }
        #expect(error.code == 2)
        #expect(error.localizedDescription.contains("--password-stdin"))
    }

    @Test("A rejected writer stops before password input and boot")
    func stagingDenied() throws {
        let path = try temporaryFile(String(decoding: example.bytes(), as: UTF8.self))
        defer { try? FileManager.default.removeItem(at: path) }
        var cli = testCLI()
        var calls = [Request.Command]()
        cli.transport = { request, _, writer in
            calls.append(request.command)
            #expect(writer != nil)
            throw Failure("Authorization denied")
        }
        let error = try #require(throws: Failure.self) {
            try cli.run(["environment", "run", path.path, "--name", "dev", "--no-input", "--password-stdin"])
        }
        #expect(error.localizedDescription == "Authorization denied")
        #expect(calls == [.createUserData])
    }

    enum Outcome: String, CaseIterable {
        case success, installFailure, checkFailure, rootAccount

        var status: Int32 {
            switch self {
            case .success: 0
            case .installFailure: 42
            case .checkFailure: 43
            case .rootAccount: 1
            }
        }

        var steps: [String] {
            switch self {
            case .success: ["install", "child", "check", "done"]
            case .installFailure: ["install", "child"]
            case .checkFailure: ["install", "child", "check"]
            case .rootAccount: []
            }
        }
    }

    @Test("Stage the recipe and execute its Bash wrapper", arguments: Outcome.allCases)
    func stagedRecipe(_ outcome: Outcome) async throws {
        let base = Environment(schema: 1, name: "base", os: .macos,
                               install: [#"test "$PWD" = "$HOME" && echo install > trace"#],
                               check: ["echo check >> trace", outcome == .checkFailure ? "exit 43" : "true"])
        let parent = try temporaryFile(String(decoding: base.bytes(), as: UTF8.self))
        defer { try? FileManager.default.removeItem(at: parent) }
        let child = Environment(schema: 1, name: "child", os: .macos, from: parent.lastPathComponent,
                                install: ["echo child >> trace", outcome == .installFailure ? "exit 42" : "true"],
                                check: ["echo done >> trace"])
        let path = try temporaryFile(String(decoding: JSONEncoder().encode(child), as: UTF8.self))
        defer { try? FileManager.default.removeItem(at: path) }

        var cli = testCLI()
        var calls = [Request.Command]()
        var staged: GuestFiles?
        var output = [String]()
        cli.output = { output.append($0) }
        cli.transport = { request, _, writer in
            calls.append(request.command)
            #expect(request.name == "dev")
            let wire = try JSONEncoder().encode(request)
            #expect(!String(decoding: wire, as: UTF8.self).contains("echo install"))
            if request.command == .createUserData {
                #expect(request.user == "builder")
                #expect(request.cpus == 4)
                #expect(request.memory == 8 * gib)
                #expect(request.disk == 64 * gib)
                #expect(request.ephemeral == true)
                #expect(request.account?.remoteLogin == false)
                let callback = try #require(writer)
                staged = try callback.takePayload()
                #expect(throws: Failure.self) { try callback.takePayload() }
            } else {
                #expect(writer == nil)
            }
            if request.command == .run {
                #expect(request.volumes == ["cache", "work"])
                #expect(request.share == path.deletingLastPathComponent().resolvingSymlinksInPath().path)
            }
            #expect(request.password == (request.command == .run ? "fixture" : nil))
            return Response(machines: [Status(machine: sample(firstBoot: true), state: "stopped")])
        }
        try await confirmation("Read the first-boot password once") { read in
            cli.readPassword = { piped in
                read()
                #expect(piped)
                return "fixture"
            }
            try cli.run(["environment", "run", path.path, "--name", "dev", "--user", "builder",
                         "--cpus", "4", "--memory", "8G", "--disk", "64G", "--ephemeral",
                         "--volume", "cache", "--volume", "work", "--share", path.deletingLastPathComponent().path,
                         "--no-input", "--no-remote-login", "--password-stdin"])
        }
        #expect(calls == [.createUserData, .inspect, .run])
        #expect(!output.joined().contains("echo install"))
        let files = try #require(staged)
        #expect(files.keys.isEmpty)
        try withGuestRoot { root, fd, device in
            try GuestScript.writeGuestFiles(root: fd, device: device, owner: geteuid(), group: getegid(),
                                            user: "builder", scriptBytes: files.script, keys: files.keys)
            let stagedURL = root.appendingPathComponent("Library/\(GuestScript.script)")
            let script = try String(contentsOf: stagedURL, encoding: .utf8)
            try runWrapper(script, in: root, outcome: outcome)
        }
    }

    // Run the complete generated shell structure, including its quoted here-document.
    // Simulate only guest account lookup and the user switch. Never run sudo on the host.
    private func runWrapper(_ script: String, in root: URL, outcome: Outcome) throws {
        let home = root.appendingPathComponent("guest home")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false)
        let lookup = "/usr/bin/id -u builder"
        let switchUser = "exec /usr/bin/sudo -n -H -u builder --"
        try #require(script.contains(lookup) && script.contains(switchUser))
        let sandbox = script
            .replacingOccurrences(of: lookup, with: outcome == .rootAccount ? "echo 0" : "echo 501")
            .replacingOccurrences(of: switchUser, with: "export HOME=\"$GUEST_HOME\"\nexec")
        try #require(!sandbox.contains("sudo"))
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = ["-c", sandbox]
        process.environment = ["HOME": root.path, "GUEST_HOME": home.path, "PATH": "/usr/bin:/bin"]
        process.currentDirectoryURL = root
        process.standardInput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationReason == .exit)
        #expect(process.terminationStatus == outcome.status)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("trace").path))
        let log = home.appendingPathComponent("trace")
        if outcome.steps.isEmpty {
            #expect(!FileManager.default.fileExists(atPath: log.path))
        } else {
            let steps = try String(contentsOf: log, encoding: .utf8).split(separator: "\n").map(String.init)
            #expect(steps == outcome.steps)
        }
    }

    @Test("Local and registry previews reject the same invalid creation options", arguments: [
        (["--cpus", "0"], "CPU count must be positive"),
        (["--memory", "oops"], "whole GiB"), (["--disk", "oops"], "whole GiB"),
        (["--user", "root"], "non-root guest login"),
        (["--offline-keys", "--no-remote-login"], "--offline-keys requires --ssh-key"),
        (["--ssh-key", "missing.pub"], "Use --offline-keys")
    ])
    func invalidRecipePreview(flags: [String], diagnostic: String) throws {
        let file = try temporaryFile(String(decoding: example.bytes(), as: UTF8.self))
        defer { try? FileManager.default.removeItem(at: file) }
        for source in [file.path, "oci://example.com/team/runner:ci"] {
            var cli = testCLI()
            cli.output = { _ in Issue.record("Printed success for invalid recipe options") }
            let error = try #require(throws: Failure.self) {
                try cli.run(["environment", "run", source, "--name", "dev", "--dry-run"] + flags)
            }
            #expect(error.code == 2)
            #expect(error.localizedDescription.contains(diagnostic))
        }
    }

    @Test func registryPreview() throws {
        let pinned = "ghcr.io/spooky-labs/example@sha256:" + String(repeating: "a", count: 64)
        #expect(try Registry("oci://" + pinned).reference == pinned)
        #expect(throws: Failure.self) { try Registry(pinned, identity: "https://github.com/Spooky-Labs") }
        var cli = testCLI()
        var preview = ""
        cli.output = { preview = $0 }
        try cli.run(["run","oci://ghcr.io/spooky-labs/github-runner:1","--name","dev","--dry-run"])
        #expect(preview.contains("Would verify"))
        #expect(preview.contains("create dev"))
    }
}
