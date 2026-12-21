import CryptoKit
import Foundation
import Testing
@testable import SpookCore

// A reproducible stream for synthetic test inputs only.
private struct Corpus {
    var state: UInt64

    mutating func next(_ count: Int) -> Int {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Int((state >> 32) % UInt64(count))
    }

    mutating func text(_ alphabet: String, length: Int) -> String {
        let chars = Array(alphabet)
        return String((0..<length).map { _ in chars[next(chars.count)] })
    }
}

@Suite("Parser properties")
struct ParserPropertyTests {
    static let seed = ProcessInfo.processInfo.environment["SPOOK_TEST_SEED"].flatMap(UInt64.init) ?? 444

    @Test(.serialized, arguments: (0..<32).map { seed &+ UInt64($0) })
    func roundTripsAndRejections(seed: UInt64) throws {
        var inputs = Corpus(state: seed)
        for _ in 0..<8 {
            let length = inputs.next(63)
            let name = "v" + inputs.text("abcdefghijklmnopqrstuvwxyz0123456789_-", length: length)
            let cpus = 1 + inputs.next(64)
            let parsed = try Spook.Create.parse([name, "--cpus", String(cpus)])
            #expect(parsed.name == name && parsed.creation.cpus == cpus)
            #expect(throws: (any Error).self) {
                try Spook.Create.parse([name, "--cpus", "\(cpus)x"])
            }

            let step = inputs.text("abc '\"\\\n\t🚀界", length: length)
            var recipe = Environment(schema: 1, name: name, os: .macos, install: ["echo " + step], check: ["true"])
            let bytes = try recipe.bytes()
            let decoded = try Environment.decode(bytes)
            #expect(decoded.install == recipe.install && decoded.name == name)
            recipe.check = [step + "\0"]
            let invalid = try JSONEncoder().encode(recipe)
            let invalidStep = try #require(throws: Failure.self) { try Environment.decode(invalid) }
            #expect(invalidStep.localizedDescription.contains("check[0]"))

            let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            func manifest(size: Int) -> Data {
                Data("""
                {"schemaVersion":2,"mediaType":"application/vnd.oci.image.manifest.v1+json",
                 "artifactType":"\(Registry.type)","layers":[{"mediaType":"\(Registry.type)+json",
                 "digest":"sha256:\(digest)","size":\(size)}]}
                """.utf8)
            }
            let valid = manifest(size: bytes.count)
            #expect(try Registry.validate(bytes, manifest: valid).name == name)
            var changed = bytes
            changed[inputs.next(bytes.count)] ^= 1
            let failure = try #require(throws: Failure.self) { try Registry.validate(changed, manifest: valid) }
            #expect(failure.localizedDescription == "Environment digest mismatch.")
            let oversized = manifest(size: 1_048_577 + inputs.next(65_536))
            #expect(throws: Failure.self) { try Registry.layer(oversized) }

            let request = Request(command: .inspect, name: name)
            let wire = try JSONEncoder().encode(request)
            let received = try JSONDecoder().decode(Request.self, from: wire)
            #expect(received.name == name && received.command == .inspect)
            let truncated = Data(wire.prefix(inputs.next(wire.count)))
            #expect(throws: DecodingError.self) { try JSONDecoder().decode(Request.self, from: truncated) }

            let config = try JSONEncoder().encode(sample(name, firstBoot: cpus.isMultiple(of: 2)))
            let stored = try JSONDecoder().decode(Machine.self, from: config)
            #expect(stored.name == name && stored.firstBoot == cpus.isMultiple(of: 2))
            var fields = try #require(JSONSerialization.jsonObject(with: config) as? [String: Any])
            fields["guest"] = "unknown-" + name
            let unknownOS = try JSONSerialization.data(withJSONObject: fields)
            #expect(throws: DecodingError.self) { try JSONDecoder().decode(Machine.self, from: unknownOS) }
        }
    }
}
