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

    @Test func resolveAndApply() throws {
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
        cli.transport = { request,_ in
            #expect(request.command == .inspect)
            return Response(machines: [Status(machine: sample(), state: "running")])
        }
        var script = ""
        cli.setupScript = { file,_ in script = String(decoding: try file.readToEnd() ?? Data(), as: UTF8.self) }
        try cli.run(["environment","build",child.path,"--output",output.path])
        let built = try Environment.decode(Data(contentsOf: output))
        #expect(built.from == nil)
        #expect(built.install == ["echo install", "echo child"])
        #expect(built.check == ["echo check", "echo done"])
        try cli.run(["environment", "apply", "dev", output.path])
        let steps = script.split(separator: "\n").filter { $0.hasPrefix("echo ") }.map(String.init)
        #expect(steps == ["echo install", "echo child", "echo check", "echo done"])

        let previous = Data("existing contents".utf8)
        try previous.write(to: output)
        let error = try #require(throws: CocoaError.self) {
            try cli.run(["environment", "build", child.path, "--output", output.path])
        }
        #expect(error.code == .fileWriteFileExists)
        #expect(try Data(contentsOf: output) == previous)
        try JSONEncoder().encode(leaf).write(to: base)
        let cycle = try #require(throws: Failure.self) { try Environment.load(child.path) }
        #expect(cycle.localizedDescription.contains("distinct ancestors"))
        let portable = try #require(throws: Failure.self) { try Environment.decode(JSONEncoder().encode(leaf)) }
        #expect(portable.localizedDescription.contains("Portable environments"))
    }

    @Test(.tags(.guestSSH))
    func replacementGuestNeverReceivesSetup() async throws {
        try await confirmation("No script delivery after replacement", expectedCount: 0) { delivered in
            var cli = testCLI()
            var original = sample()
            original.instanceID = UUID()
            var replacement = original
            replacement.instanceID = UUID()
            var inspections = 0
            cli.transport = { request, _ in
                #expect(request.command == .inspect)
                inspections += 1
                let machine = inspections == 1 ? original : replacement
                return Response(machines: [Status(machine: machine, state: "running")])
            }
            cli.setupScript = { _, _ in delivered() }
            let failure = try #require(throws: Failure.self) { try cli.applyEnvironment(example, to: "dev") }
            #expect(failure.localizedDescription.contains("identity or address changed"))
            #expect(inspections == 2)
        }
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
