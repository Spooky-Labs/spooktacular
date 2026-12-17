import Foundation
import ArgumentParser

/// A versioned collection of shell steps that run only inside a guest.
struct Environment: Codable {
    /// Wire format revision.
    let schema: Int
    /// A short display name independent of the VM name.
    let name: String
    /// Required guest operating system.
    let os: Guest
    /// Optional local parent recipe relative to the authoring file.
    var from: String?
    /// Shell fragments executed in parent-first order.
    var install: [String]
    /// Shell fragments that validate the completed guest.
    var check: [String]

    /// Rejects unknown fields, oversized documents and unresolved remote inheritance.
    static func decode(_ data: Data, local: Bool = false) throws -> Self {
        guard data.count <= 1_048_576 else { throw Failure("Environment file exceeds 1 MiB.") }
        guard let document = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) else {
            throw Failure("Malformed environment JSON. Check the JSON syntax.")
        }
        guard let fields = document as? [String: Any] else {
            throw Failure("Expected a JSON object for the environment.")
        }
        if let key = fields.keys.filter({ CodingKeys(stringValue: $0) == nil }).min() {
            // Recipe keys can come from an untrusted registry. Keep terminal output bounded and escaped.
            let label = key.unicodeScalars.prefix(64).map { $0.escaped(asASCII: true) }.joined()
            let suffix = key.unicodeScalars.count > 64 ? "…" : ""
            throw Failure("Unknown environment field \"\(label)\(suffix)\". Use schema, name, os, from, install or check.")
        }
        let value: Self
        do {
            value = try JSONDecoder().decode(Self.self, from: data)
        } catch DecodingError.keyNotFound(let key, _) {
            throw Failure("Missing required environment field \"\(key.stringValue)\".")
        } catch DecodingError.typeMismatch(_, let context), DecodingError.valueNotFound(_, let context),
                DecodingError.dataCorrupted(let context) {
            guard let field = context.codingPath.first?.stringValue else {
                throw Failure("Malformed environment JSON. Check the JSON syntax.")
            }
            throw invalid(field, index: context.codingPath.last?.intValue)
        }
        guard value.schema == 1 else { throw invalid("schema") }
        guard validIdentifier(value.name) else { throw invalid("name") }
        guard local || value.from == nil else {
            throw Failure("Portable environments cannot include a parent in \"from\". Run spook environment build first.")
        }
        for (field, steps) in [("install", value.install), ("check", value.check)] {
            guard !steps.isEmpty else { throw invalid(field) }
            for (index, step) in steps.enumerated() {
                guard !step.contains("\0"), !step.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw invalid(field, index: index)
                }
            }
        }
        return value
    }

    /// Describes the expected value without printing recipe commands or decoder internals.
    private static func invalid(_ field: String, index: Int? = nil) -> Failure {
        let expected: String
        switch field {
        case "schema": expected = "the integer 1"
        case "name": expected = "1–63 lowercase ASCII letters, digits, underscores or hyphens, starting with a letter"
        case "os": expected = "\"macos\" or \"linux\""
        case "from": expected = "a parent path string or null"
        default:
            expected = index == nil ? "a nonempty array of shell commands" : "a nonblank command string without NUL"
        }
        let path = field + (index.map { "[\($0)]" } ?? "")
        return Failure("Invalid environment field \"\(path)\". Expected \(expected).")
    }

    /// Resolves up to eight local documents, rejecting cycles and mixed guest operating systems.
    static func load(_ path: String, ancestors: Set<URL> = []) throws -> Self {
        let url = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
        guard ancestors.count < 8, !ancestors.contains(url),
              try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw Failure("Expected a regular recipe file and at most eight distinct ancestors.")
        }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var value = try decode(file.read(upToCount: 1_048_577) ?? Data(), local: true)
        if let parent = value.from {
            let source = url.deletingLastPathComponent().appendingPathComponent(parent)
            let base = try load(source.path, ancestors: ancestors.union([url]))
            guard base.os == value.os else { throw Failure("Parent and child must use the same guest OS.") }
            value.install = base.install + value.install
            value.check = base.check + value.check
            value.from = nil
        }
        _ = try value.bytes()
        return value
    }

    /// Produces a self-contained payload suitable for publishing.
    func bytes() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(self)
        guard from == nil else { throw Failure("Resolve the environment field \"from\" before publishing.") }
        guard data.count <= 1_048_576 else { throw Failure("Resolved environment exceeds 1 MiB.") }
        return data
    }

    /// Writes the resolved document without overwriting an existing path.
    func write(_ destination: String, cli: CLI) throws {
        if cli.dryRun { return try cli.result("Would write \(name) to \(destination).") }
        try bytes().write(to: URL(fileURLWithPath: destination), options: .withoutOverwriting)
        try cli.result("Wrote \(name) to \(destination).")
    }
}

extension CLI {
    /// Streams the recipe over a trusted SSH connection. No recipe code executes on the host.
    func applyEnvironment(_ recipe: Environment, to name: String, pinned: String? = nil) throws {
        guard validIdentifier(name) else { throw Failure("Invalid machine name.") }
        if dryRun { return try result("Would apply \(recipe.name) to \(name).") }
        let status = try inspect(name)
        guard status.machine.guest == recipe.os, status.state == "running" else {
            throw Failure("Start a matching \(recipe.os.rawValue) guest before applying this environment.")
        }
        let script = (recipe.install + recipe.check).map { "(\nset -eu\n" + $0 + "\n)\n" }.joined()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data(script.utf8).write(to: url, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: url) }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        try checkSSHGuest(status.machine)
        if let pinned { try GuestShell.system.runSetup(file, on: status.machine, pinned: pinned) }
        else { try setupScript(file, status.machine) }
        try result("Installed and checked \(recipe.name) on \(name).")
    }

    /// Creates a new machine, waits for SSH and applies an authenticated or locally trusted recipe.
    func launchEnvironment(_ options: Spook.EnvRun) throws {
        let remote = options.environment.hasPrefix("oci://")
        guard validIdentifier(options.name), remote || options.identity == nil else { throw Failure("Check the VM name and publisher.") }
        let recipe: Environment
        if remote {
            let registry = try Registry(String(options.environment.dropFirst(6)), identity: options.identity)
            if dryRun { return try result("Would verify \(options.environment), create \(options.name) and run guest setup.") }
            recipe = try registry.pull()
        } else { recipe = try Environment.load(options.environment) }
        var createOptions = try Spook.Create.parse([options.name])
        createOptions.os = recipe.os.rawValue
        createOptions.user = options.user
        createOptions.cpus = options.cpus
        createOptions.memory = options.memory
        createOptions.disk = options.disk
        createOptions.ephemeral = options.ephemeral
        createOptions.image = options.image
        createOptions.ipsw = options.ipsw
        let pinned = try options.hostKey.map(publicKey)
        if recipe.os == .macos {
            guard pinned == nil, let key = options.sshKey, !noInput || options.passwordStdin else {
                throw Failure("Supply --ssh-key and, for unattended first boot, --password-stdin.")
            }
            createOptions.keys = [key]
        } else if options.sshKey != nil || options.passwordStdin || pinned == nil {
            throw Failure("Use --host-key with the Linux guest host public key and preconfigure login on the disk.")
        }
        var child = self
        child.asJSON = false
        child.quiet = asJSON || quiet
        child.output = { _ in }
        try child.create(createOptions)
        if dryRun { return try result("Would create \(options.name) and apply \(recipe.name).") }
        try child.startMachine(options.name, wait: true, setupPath: nil, seconds: 1800,
                               piped: options.passwordStdin, volumes: options.volume, share: options.share)
        try applyEnvironment(recipe, to: options.name, pinned: pinned)
    }
}
