import Foundation

extension CLI {
    /// Encodes a value as a single sorted JSON line and sends it to the output sink.
    func json<T: Encodable>(_ item: T) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        output(String(decoding: try encoder.encode(item), as: UTF8.self))
    }

    /// Routes status, warning, and progress text according to quiet mode and the selected output format.
    func message(_ text: String, _ tone: TerminalColors.Tone = .success) {
        if tone == .progress || tone == .warning {
            guard !quiet && !asJSON else { return }
            if let diagnostics { diagnostics(colors.paint(text, tone, stderr: true)); return }
        }
        if !quiet || asJSON { output(colors.paint(text, tone)) }
    }

    /// Emits a success message as plain text or a JSON object.
    func result(_ message: String, _ tone: TerminalColors.Tone = .success) throws {
        if asJSON { try json(["message": message]) }
        else { self.message(message, tone) }
    }

    /// Renders aligned columns with state colors, switching to labeled records on narrow terminals.
    func table(_ rows: [[String]]) {
        guard let first = rows.first else { return }
        let widths = first.indices.map { index in rows.map { $0[index].count }.max() ?? 0 }
        if colors.stdoutTTY && widths.reduce(0,+) + (first.count-1)*2 > terminalSize().width {
            for row in rows.dropFirst() {
                for (key, value) in zip(first, row) { output("\(key)  \(value)") }
                output("")
            }
            if rows.count == 1 { output("No entries.") }
            return
        }
        let stateColumn = first.firstIndex(of: "STATE")
        for (number, row) in rows.enumerated() {
            let line = row.enumerated().map { index, value in
                // Padding is based on the original text, never on the ANSI bytes.
                let padding = index == row.count - 1 ? "" : String(repeating: " ", count: widths[index] - value.count)
                if number > 0, index == stateColumn, let tone = TerminalColors.Tone.state(value) {
                    return colors.paint(value, tone) + padding
                }
                return value + padding
            }.joined(separator: "  ")
            output(number == 0 ? colors.paint(line, .heading) : line)
        }
    }
}
