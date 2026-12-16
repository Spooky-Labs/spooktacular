import Foundation

/// The operator's preference for ANSI terminal styling.
enum ColorMode: String {
    /// Detect support independently for each output stream.
    case auto
    /// Force ANSI styling even when redirected.
    case always
    /// Use plain text for every stream.
    case never
}

/// Resolves semantic output colors against terminal capabilities and user preferences.
struct TerminalColors {
    /// The visual role of a piece of CLI output.
    enum Tone {
        /// A heading or column label.
        case heading
        /// A successful operation or running machine.
        case success
        /// A caution or paused state.
        case warning
        /// Work in progress or a lifecycle transition.
        case progress
        /// A machine without an active runtime.
        case stopped
        /// A failure or unexpected state.
        case error

        /// Maps a known VM state to a color role and leaves unknown states unstyled.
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

    /// The selected color policy.
    var mode = ColorMode.auto
    /// Environment values used to detect terminal support and color opt-outs.
    var environment = ProcessInfo.processInfo.environment
    /// Whether standard output is attached to a terminal.
    var stdoutTTY = isatty(STDOUT_FILENO) == 1
    /// Whether standard error is attached to a terminal.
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

    /// Wraps nonempty text with the requested ANSI style when the destination supports it.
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

    /// Formats an error for standard error with a program prefix and trailing newline.
    func diagnostic(_ error: Error) -> String {
        paint("spook: \(error.localizedDescription)", .error, stderr: true) + "\n"
    }

    /// Highlights recognized service and entitlement states while preserving their wording.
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
