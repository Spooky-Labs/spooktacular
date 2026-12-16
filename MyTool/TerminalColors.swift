import Foundation

enum ColorMode: String {
    case auto, always, never
}

extension Arguments {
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

struct TerminalColors {
    enum Tone {
        case heading, success, warning, progress, stopped, error

        static func state(_ name: String) -> Self? {
            switch name {
            case "running": return .success
            case "paused": return .warning
            case "starting", "stopping", "pausing", "resuming", "transitioning": return .progress
            case "stopped": return .stopped
            case "error": return .error
            default: return nil
            }
        }
    }

    var mode = ColorMode.auto
    var environment = ProcessInfo.processInfo.environment
    var stdoutTTY = isatty(STDOUT_FILENO) == 1
    var stderrTTY = isatty(STDERR_FILENO) == 1

    private func enabled(tty: Bool) -> Bool {
        switch mode {
        case .always: return true
        case .never: return false
        case .auto:
            return tty && environment["TERM"] != "dumb" && (environment["NO_COLOR"] ?? "").isEmpty
        }
    }

    // Match the mint in the README terminal, with fallbacks for indexed palettes.
    private var mint: String {
        let term = environment["TERM"] ?? ""
        let colorTerm = environment["COLORTERM"]?.lowercased()
        if mode == .always || colorTerm == "truecolor" || colorTerm == "24bit"
            || term.contains("direct") || term.contains("truecolor") {
            return "38;2;89;255;215"
        }
        return term.contains("256color") ? "38;5;86" : "32"
    }

    func paint(_ text: String, _ tone: Tone, stderr: Bool = false) -> String {
        guard !text.isEmpty, enabled(tty: stderr ? stderrTTY : stdoutTTY) else { return text }
        let code: String
        switch tone {
        case .heading: code = "1;90"
        case .success: code = mint
        case .warning: code = "33"
        case .progress: code = "36"
        case .stopped: code = "90"
        case .error: code = "31"
        }
        return "\u{1B}[\(code)m\(text)\u{1B}[0m"
    }

    func diagnostic(_ error: Error) -> String {
        paint("spook: \(error.localizedDescription)", .error, stderr: true) + "\n"
    }

    func serviceStatus(_ message: String) -> String {
        message.components(separatedBy: "\n").map { line in
            switch line.split(separator: " ").first {
            case "Service" where line.hasSuffix(" online"):
                return String(line.dropLast("online".count)) + paint("online", .success)
            case "Virtualization", "vmnet":
                for (suffix, tone) in [("missing entitlement", Tone.error), ("entitled", .success)] {
                    if line.hasSuffix(suffix) { return String(line.dropLast(suffix.count)) + paint(suffix, tone) }
                }
                return line
            default: return line
            }
        }.joined(separator: "\n")
    }
}
