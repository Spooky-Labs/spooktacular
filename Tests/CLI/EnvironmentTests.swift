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
        var cli = CLI()
        cli.output = { _ in }
        cli.transport = { request,_ in
            #expect(request.command == .inspect)
            return Response(machines: [Status(machine: sample(), state: "running")])
        }
        var script = ""
        cli.setupScript = { file,_ in script = String(decoding: try file.readToEnd() ?? Data(), as: UTF8.self) }
        try cli.run(["environment","build",child.path,"--output",output.path])
        let built = try Environment.decode(Data(contentsOf: output))
        #expect(built.from == nil && built.install == ["echo install","echo child"])
        try cli.run(["environment","apply","dev",output.path])
        #expect(script.contains("echo child") && script.contains("echo done"))
        #expect(throws: (any Error).self) { try cli.run(["environment","build",child.path,"--output",output.path]) }
        try JSONEncoder().encode(leaf).write(to: base)
        #expect(throws: Failure.self) { try Environment.load(child.path) }
        #expect(throws: Failure.self) { try Environment.decode(JSONEncoder().encode(leaf)) }
    }

    @Test func registryBoundaries() throws {
        let bytes = try example.bytes()
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let manifest = Data("""
        {"schemaVersion":2,"mediaType":"application/vnd.oci.image.manifest.v1+json","artifactType":"\(Registry.type)",
         "layers":[{"mediaType":"\(Registry.type)+json","digest":"sha256:\(digest)","size":\(bytes.count)}]}
        """.utf8)
        #expect(try Registry.validate(bytes, manifest: manifest).name == "base")
        #expect(throws: Failure.self) { try Registry.validate(Data(repeating: 1, count: bytes.count), manifest: manifest) }
        #expect(throws: Failure.self) { try Registry.layer(Data("{}".utf8)) }
        for invalid in ["--output=x","../x:t","host/image","host/name@sha256:incomplete","https://example.com/name:1"] {
            #expect(throws: Failure.self) { try Registry(invalid) }
        }
        var cli = CLI()
        cli.transport = { _,_ in Issue.record("Preview contacted daemon"); throw Failure("offline") }
        cli.output = { _ in }
        try cli.run(["run","oci://ghcr.io/spooky-labs/github-runner:1","--name","dev","--dry-run"])
    }
}
