import Foundation

final class ProgressRenderer {
    private let cli: CLI
    private let queue = DispatchQueue(label: "spook.progress")
    private var timer: DispatchSourceTimer?
    private let started = Date()

    init(cli: CLI) { self.cli = cli }

    func start(_ id: UUID) {
        guard cli.diagnostics != nil, !cli.quiet, !cli.asJSON, cli.colors.stderrTTY,
              cli.colors.environment["TERM"] != "dumb", cli.colors.environment["SPOOK_REDUCE_MOTION"] != "1" else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.5, repeating: 1)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let request = Request(command: .progress, operation: id)
            let progress = try? sendRequest(request, image: nil, timeout: .now() + 0.75).progress
            let line = Self.describe(progress, elapsed: Int(-started.timeIntervalSinceNow))
            let clipped = String(line.prefix(terminalSize(STDERR_FILENO).width - 1))
            FileHandle.standardError.write(Data(("\r\u{1b}[K" + cli.colors.paint(clipped, .progress, stderr: true)).utf8))
        }
        self.timer = timer
        timer.resume()
    }

    static func describe(_ progress: JobProgress?, elapsed: Int) -> String {
        var text = progress?.stage ?? "Working"
        if let n = progress?.completed, let total = progress?.total, total > 0, n >= 0 {
            let fraction = min(1, Double(n) / Double(total))
            let count = Int(fraction * 16)
            text += " [" + String(repeating: "=", count: count) + String(repeating: " ", count: 16-count)
            text += "] \(Int(fraction * 100))%"
            if let rate = progress?.bytesPerSecond, rate.isFinite && rate > 1 && total >= n {
                text += String(format: "  %.1f MiB/s  %.0fs left", rate / 1048576, Double(total-n) / rate)
            }
        }
        return "\(text)  \(elapsed)s"
    }

    func stop() {
        guard let timer else { return }
        timer.cancel()
        queue.sync { FileHandle.standardError.write(Data("\r\u{1b}[K".utf8)) }
        self.timer = nil
    }
}

func terminalSize(_ fd: Int32 = STDOUT_FILENO) -> (width: Int, height: Int) {
    var size = winsize()
    guard ioctl(fd, TIOCGWINSZ, &size) == 0, size.ws_col > 0, size.ws_row > 0 else { return (100,24) }
    return (max(2,Int(size.ws_col)), Int(size.ws_row))
}
