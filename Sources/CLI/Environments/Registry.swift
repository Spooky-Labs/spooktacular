import Foundation
import CryptoKit

/// Publishes one JSON layer and checks its signer, digest, type and structure before use.
struct Registry {
    /// OCI artifact type for the environment format.
    static let type = "application/vnd.spooktacular.environment.v1"
    /// Fully qualified repository with a tag or digest.
    let reference: String
    private let repository: String
    private let signer: String

    /// Requires an explicit tag or SHA-256 digest and an exact trusted workflow identity.
    init(_ reference: String, identity: String? = nil) throws {
        let ref = reference.hasPrefix("oci://") ? String(reference.dropFirst(6)) : reference
        guard let match = ref.wholeMatch(of: #/([a-z0-9][a-z0-9.-]*(?::[0-9]+)?(?:\/[a-z0-9][a-z0-9._-]*)+)(?::[a-zA-Z0-9_][a-zA-Z0-9_.-]{0,127}|@sha256:[0-9a-f]{64})/#) else {
            throw Failure("Use registry/repository:tag or registry/repository@sha256:digest.")
        }
        self.reference = ref
        repository = String(match.1)
        signer = identity ?? "https://github.com/Spooky-Labs/spooktacular/.github/workflows/release.yml@refs/tags/v\(spookVersion)"
        guard signer.hasPrefix("https://github.com/"), signer.contains("/.github/workflows/"), signer.contains("@refs/") else {
            throw Failure("Expected an exact GitHub Actions signing workflow URL including its ref.")
        }
    }

    private static func digest(_ bytes: Data) -> String {
        "sha256:" + SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }

    /// Reads a single bounded OCI descriptor. Registry filenames never select destination paths.
    static func layer(_ manifest: Data) throws -> (hash: String, size: Int) {
        guard manifest.count <= 65536,
              let object = try JSONSerialization.jsonObject(with: manifest) as? [String: Any],
              object["schemaVersion"] as? Int == 2,
              object["mediaType"] as? String == "application/vnd.oci.image.manifest.v1+json",
              object["artifactType"] as? String == type,
              let layers = object["layers"] as? [[String: Any]], layers.count == 1,
              layers[0]["mediaType"] as? String == type + "+json",
              let hash = layers[0]["digest"] as? String, hash.wholeMatch(of: #/sha256:[0-9a-f]{64}/#) != nil,
              let size = layers[0]["size"] as? Int, (1...1_048_576).contains(size) else {
            throw Failure("Expected a single Spooktacular v1 environment layer of at most 1 MiB.")
        }
        return (hash,size)
    }

    /// Rejects truncated or substituted registry payloads even when transport succeeds.
    static func validate(_ bytes: Data, manifest: Data) throws -> Environment {
        let descriptor = try layer(manifest)
        guard bytes.count == descriptor.size, digest(bytes) == descriptor.hash else { throw Failure("Environment digest mismatch.") }
        return try Environment.decode(bytes)
    }

    private func temporary<T>(_ body: (URL) throws -> T) throws -> T {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: dir) }
        return try body(dir)
    }

    private func tool(_ name: String, _ arguments: [String], in directory: URL) throws {
        let process = Process()
        process.currentDirectoryURL = directory
        let paths = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").filter { $0.hasPrefix("/") }
        guard let path = paths.map({ String($0) + "/" + name }).first(where: FileManager.default.isExecutableFile) else {
            throw Failure("Registry operations require ORAS and Cosign. Run brew install oras cosign.")
        }
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.standardError
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure("\(name) failed. Check authentication, reference and publisher.") }
    }

    /// Fetches the manifest once, verifies its digest with Sigstore and downloads only the verified layer.
    func pull() throws -> Environment {
        try temporary { dir in
            try tool("oras", ["manifest","fetch","--output","manifest.json",reference], in: dir)
            let manifest = try Data(contentsOf: dir.appendingPathComponent("manifest.json"), options: .mappedIfSafe)
            let descriptor = try Self.layer(manifest)
            let pinned = repository + "@" + Self.digest(manifest)
            guard !reference.contains("@") || pinned == reference else { throw Failure("Manifest digest mismatch.") }
            try tool("cosign", ["verify","--certificate-identity",signer,
                                "--certificate-oidc-issuer","https://token.actions.githubusercontent.com",pinned], in: dir)
            try tool("oras", ["blob","fetch","--output","environment.json",repository + "@" + descriptor.hash], in: dir)
            let bytes = try Data(contentsOf: dir.appendingPathComponent("environment.json"), options: .mappedIfSafe)
            return try Self.validate(bytes, manifest: manifest)
        }
    }

    /// Signs the digest of the exact manifest exported by ORAS, independently of later tag changes.
    func push(_ environment: Environment) throws -> String {
        guard !reference.contains("@") else { throw Failure("Specify a destination tag.") }
        return try temporary { dir in
            let bytes = try environment.bytes()
            try bytes.write(to: dir.appendingPathComponent("environment.json"))
            try tool("oras", ["push","--artifact-type",Self.type,"--export-manifest","manifest.json",
                              reference,"environment.json:" + Self.type + "+json"], in: dir)
            let manifest = try Data(contentsOf: dir.appendingPathComponent("manifest.json"))
            _ = try Self.validate(bytes, manifest: manifest)
            let pinned = repository + "@" + Self.digest(manifest)
            try tool("cosign", ["sign","--yes",pinned], in: dir)
            return pinned
        }
    }
}

extension CLI {
    /// Validates local input before invoking the signing tools.
    func publishEnvironment(_ options: Spook.EnvPush) throws {
        let registry = try Registry(options.reference)
        let recipe = try Environment.load(options.file)
        if dryRun { return try result("Would publish \(recipe.name) to \(registry.reference).") }
        try result(registry.push(recipe))
    }

    /// Exports a verified recipe for review without running it.
    func downloadEnvironment(_ options: Spook.EnvPull) throws {
        let registry = try Registry(options.reference, identity: options.identity)
        if dryRun { return try result("Would verify \(registry.reference) and write \(options.output).") }
        try registry.pull().write(options.output, cli: self)
    }
}
