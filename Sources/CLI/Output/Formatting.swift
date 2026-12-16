import Foundation

extension CLI {
    func json<T: Encodable>(_ item: T) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        output(String(decoding: try encoder.encode(item), as: UTF8.self))
    }

    func message(_ text: String, _ tone: TerminalColors.Tone = .success) {
        output(colors.paint(text, tone))
    }

    func showHelp() {
        let headings = ["Usage", "Commands", "Create options", "Output"]
        output(help.components(separatedBy: "\n").map {
            headings.contains($0) ? colors.paint($0, .heading) : $0
        }.joined(separator: "\n"))
    }

    func table(_ rows: [[String]]) {
        guard let first = rows.first else { return }
        let widths = first.indices.map { index in rows.map { $0[index].count }.max() ?? 0 }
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
