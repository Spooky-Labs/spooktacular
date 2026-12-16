import Foundation
import Configuration

/// Reads per-user defaults and named profiles, applying environment overrides.
struct Settings {
    /// The user's JSON configuration location.
    var file = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/spook/config.json")
    /// The environment used to resolve overrides.
    var environment = ProcessInfo.processInfo.environment

    /// Converts a positive whole number of gibibytes such as `8G` into a byte count.
    static func size(_ value: String) throws -> UInt64 {
        guard value.uppercased().hasSuffix("G"), let n = UInt64(value.dropLast()),
              n > 0, n <= UInt64(Int64.max) / gib else { throw Failure("Use whole GiB, e.g. 8G.", code: 2) }
        return n * gib
    }

    /// Checks that a setting has a supported path and a valid value.
    func validate(_ key: String, _ value: String) throws {
        let path = key.components(separatedBy: ".")
        guard (path.count == 2 && path[0] == "defaults") ||
              (path.count == 3 && path[0] == "profiles" && validIdentifier(path[1])) else {
            throw Failure("Use defaults.KEY or profiles.NAME.KEY.", code: 2)
        }
        switch path.last {
        case "memory", "disk": _ = try Self.size(value)
        case "cpus": guard let n = Int(value), n > 0 else { throw Failure("CPU count must be positive.", code: 2) }
        case "user": guard validIdentifier(value) else { throw Failure("Invalid guest username.", code: 2) }
        case "timeout" where path.count == 2:
            guard let n = Int(value), (1...86400).contains(n) else { throw Failure("Use 1–86400 seconds.", code: 2) }
        default: throw Failure("Supported keys are cpus, memory, disk, user and defaults.timeout.", code: 2)
        }
    }

    /// Reads saved values or returns an empty dictionary when no configuration exists.
    func saved() throws -> [String: String] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [:] }
        let data = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: file))
        for (k,v) in data { try validate(k,v) }
        return data
    }

    /// Lists distinct profile names in alphabetical order.
    func profileNames() throws -> [String] {
        Array(Set(try saved().keys.filter { $0.hasPrefix("profiles.") }.map {
            $0.components(separatedBy: ".")[1]
        })).sorted()
    }

    /// Resolves environment overrides, then values from the selected profile, then saved defaults.
    ///
    /// - Throws: A configuration error for an unknown profile or an invalid effective value.
    func defaults(profile: String? = nil) throws -> [String: String] {
        let data = try saved()
        if let profile, !data.keys.contains(where: { $0.hasPrefix("profiles.\(profile).") }) {
            throw Failure("Unknown profile '\(profile)'. See spook config list.", code: 2)
        }
        let config = ConfigReader(provider: EnvironmentVariablesProvider(environmentVariables: environment))
        let overrides = ["cpus": config.string(forKey: "spook.cpus"),
                         "memory": config.string(forKey: "spook.memory"),
                         "disk": config.string(forKey: "spook.disk"),
                         "user": config.string(forKey: "spook.user"),
                         "timeout": config.string(forKey: "spook.timeout")]
        var values = [String:String]()
        for (key,override) in overrides {
            let fromProfile = profile.flatMap { data["profiles.\($0).\(key)"] }
            if let value = override ?? fromProfile ?? data["defaults.\(key)"] {
                try validate("defaults.\(key)", value)
                values[key] = value
            }
        }
        return values
    }

    /// Resolves an SSH timeout between 1 and 86,400 seconds, defaulting to 600 seconds.
    func timeout(_ explicit: Int?) throws -> TimeInterval {
        let seconds = try explicit ?? defaults()["timeout"].flatMap(Int.init) ?? 600
        guard (1...86400).contains(seconds) else { throw Failure("Use a timeout of 1 to 86400 seconds.", code: 2) }
        return Double(seconds)
    }

    /// Validates a change or removal and saves it unless preview mode is enabled.
    func change(_ key: String, _ value: String?, preview: Bool) throws {
        var data = try saved()
        if let value { try validate(key, value) }
        else if data[key] == nil { throw Failure("No saved setting named \(key).") }
        data[key] = value
        if preview { return }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        try encoder.encode(data).write(to: file, options: .atomic)
    }
}

extension CLI {
    /// Routes the host library selection to the daemon and other changes to the user settings file.
    func configChange(_ key: String, value: String?) throws {
        if key == "storage.path" {
            let response = try send(Request(command: .storage, source: value, dryRun: dryRun))
            return try result(response.message)
        }
        try settings.change(key, value, preview: dryRun)
        try result((dryRun ? "Would change " : "Updated ") + key)
    }

    /// Displays saved values, effective defaults, and the service's library path when available.
    func configList() throws {
        var values = try settings.saved()
        for (k,v) in try settings.defaults() { values["effective." + k] = v }
        for (k,v) in ["cpus":"4","memory":"\(Machine.defaultMemoryGiB)G","disk":"64G","user":"developer","timeout":"600"]
            where values["effective." + k] == nil { values["effective." + k] = v }
        if let storage = try? send(Request(command: .info)).storagePath { values["storage.path"] = storage }
        if asJSON { try json(values) }
        else { table([["SETTING","VALUE"]] + values.sorted(by: { $0.key < $1.key }).map { [$0.key,$0.value] }) }
    }
}
