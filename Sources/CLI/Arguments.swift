import Foundation

struct Arguments {
    var values: [String]

    mutating func flag(_ name: String) -> Bool {
        guard let i = values.firstIndex(of: name) else { return false }
        values.remove(at: i)
        return true
    }

    mutating func option(_ name: String) throws -> String? {
        guard let i = values.firstIndex(of: name) else { return nil }
        values.remove(at: i)
        guard i < values.count, !values[i].hasPrefix("-") else { throw Failure("Missing value for \(name).") }
        return values.remove(at: i)
    }

    mutating func size(_ key: String) throws -> UInt64? {
        guard let value = try option(key) else { return nil }
        guard value.uppercased().hasSuffix("G"), let n = UInt64(value.dropLast()),
              n > 0, n <= UInt64(Int64.max) / gib else { throw Failure("Use whole GiB for \(key), e.g. 8G.") }
        return n * gib
    }

    mutating func next() throws -> String {
        guard !values.isEmpty else { throw Failure("Missing argument. See spook --help.") }
        return values.removeFirst()
    }

    func end() throws {
        if let extra = values.first { throw Failure("Unexpected argument '\(extra)'. See spook --help.") }
    }

    mutating func timeout() throws -> TimeInterval {
        guard let value = try option("--timeout") else { return 600 }
        guard let seconds = Int(value), (1...86400).contains(seconds) else {
            throw Failure("Use a timeout of 1 to 86400 seconds.")
        }
        return TimeInterval(seconds)
    }

    // Anything after "--" belongs to the guest command, including its own --color.
    mutating func colorMode() throws -> ColorMode {
        let options = values.prefix { $0 != "--" }
        let indices = options.indices.filter { options[$0] == "--color" || options[$0].hasPrefix("--color=") }
        guard let index = indices.first else { return .auto }
        guard indices.count == 1 else { throw Failure("Specify --color only once.") }
        let token = values.remove(at: index)
        let value: String
        if token == "--color" {
            guard index < values.count else { throw Failure("Missing value for --color.") }
            value = values.remove(at: index)
        } else {
            value = String(token.dropFirst("--color=".count))
        }
        guard let mode = ColorMode(rawValue: value) else {
            throw Failure("Use --color auto, always or never.")
        }
        return mode
    }
}
