import Foundation

// Restore the original tty before SSH takes over the foreground process.
/// Owns the alternate terminal screen and restores input settings before returning control.
final class DashboardScreen {
    private var saved = termios()
    private var active = false

    /// Saves the current terminal mode and enables immediate key input.
    init() throws {
        guard tcgetattr(STDIN_FILENO, &saved) == 0 else { throw Failure("Cannot read terminal settings.") }
        var mode = saved
        mode.c_lflag &= ~tcflag_t(ICANON | ECHO | ISIG)
        guard tcsetattr(STDIN_FILENO, TCSANOW, &mode) == 0 else { throw Failure("Cannot open the dashboard.") }
        active = true
        draw("\u{1b}[?1049h\u{1b}[?25l")
    }

    /// Writes a prepared frame directly to standard output.
    func draw(_ text: String) { FileHandle.standardOutput.write(Data(text.utf8)) }
    /// Restores the saved terminal state, cursor, and original screen once.
    func close() {
        guard active else { return }
        active = false
        _ = tcsetattr(STDIN_FILENO, TCSANOW, &saved)
        draw("\u{1b}[?25h\u{1b}[?1049l")
    }
    deinit { close() }

    /// Reads one available keystroke without waiting, or returns nil when idle.
    func key() throws -> UInt8? {
        var fd = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
        guard poll(&fd, 1, 0) > 0 else { return nil }
        var byte: UInt8 = 0
        guard read(STDIN_FILENO, &byte, 1) == 1 else { throw CancellationError() }
        return byte
    }
}

// Probe only the selected guest. Keep navigation responsive during SSH timeouts.
private actor SelectedUsage {
    private var text = "Reading guest counters…"

    func update(_ machine: Machine, every interval: Double) async {
        while !Task.isCancelled {
            do {
                let usage = try await Usage.read(machine)
                text = "CPU \(String(format: "%.1f", usage.cpuPercent))%   Memory \(formatSize(usage.memoryUsedBytes))   Disk \(formatSize(usage.diskUsedBytes))"
            } catch {
                text = "Guest counters unavailable. Check trusted SSH access."
            }
            do { try await Task.sleep(for: .seconds(interval)) } catch { return }
        }
    }

    func summary() -> String { text }
}

extension CLI {
    /// Whether the terminal can display an interactive screen.
    var interactiveScreen: Bool {
        colors.stdoutTTY && colors.environment["TERM"] != "dumb" && !asJSON
    }

    /// Lays out a bounded dashboard frame from an inventory snapshot and the current selection.
    func dashboardRows(_ rows: [Status], selected: Int, width: Int, height: Int, notice: String) -> [String] {
        let active = rows.filter { $0.machine.guest == .macos && !["stopped", "unavailable"].contains($0.state) }.count
        let host = ProcessInfo.processInfo
        let narrow = width < 72
        let capacity = max(1, height - 6)
        let first = max(0, selected - capacity + 1)
        let nameWidth = max(4, min(24, width - (narrow ? 16 : 54)))
        func field(_ value: String, _ count: Int) -> String {
            String(value.prefix(count)).padding(toLength: count, withPad: " ", startingAt: 0)
        }
        var lines = ["Spooktacular   \(active)/2 macOS slots used",
                     "Host   \(host.processorCount) CPUs   \(formatSize(host.physicalMemory))",
                     "  " + field("NAME", nameWidth) + " STATE" + (narrow ? "" : "        VCPU  ASSIGNED   UPTIME    IP")]
        if rows.isEmpty { lines.append("No VMs yet. Run spook create dev.") }
        for (index,row) in rows.enumerated().dropFirst(first).prefix(capacity) {
            let vm = row.machine
            let marker = selected == index ? "› " : "  "
            var line = marker + field(vm.name, nameWidth) + " " + field(row.state, 12)
            if !narrow {
                line += " " + field(String(vm.cpus), 5) + " " + field(formatSize(vm.memory), 10)
                line += " " + field(row.uptime.map { "\($0)s" } ?? "—", 9) + " " + vm.ip
            }
            lines.append(line)
        }
        lines.append(notice)
        lines.append("↑↓ Select   Enter SSH   P Pause/resume   S Stop   Q Quit")
        return lines.prefix(height).map { String($0.prefix(max(1,width-1))) }
    }

    /// Displays an interactive inventory and handles selection, SSH, pause, resume, and shutdown requests.
    func dashboard(interval: Double, guest: Bool = false) async throws {
        guard interactiveScreen, !noInput, isatty(STDIN_FILENO) == 1 else {
            return try renderMachines(await sendAsync(Request(command: .ps)).machines, network: false, all: true)
        }
        let screen = try DashboardScreen()
        defer { screen.close() }
        var probe: Task<Void, Never>?
        var observed: String?
        var usage = SelectedUsage()
        defer { probe?.cancel() }
        var selected: String?
        var rows: [Status] = []
        var notice = ""
        var confirmation: String?
        var refresh = ContinuousClock.now
        var last = ""
        while !Task.isCancelled {
            if refresh <= .now {
                rows = try await sendAsync(Request(command: .ps)).machines
                refresh = .now.advanced(by: .seconds(interval))
            }
            var index = rows.firstIndex(where: { $0.machine.name == selected }) ?? 0
            selected = rows.isEmpty ? nil : rows[index].machine.name
            let target = guest && !rows.isEmpty && rows[index].state == "running" ? rows[index].machine : nil
            if observed != target?.hostAlias {
                probe?.cancel()
                observed = target?.hostAlias
                usage = SelectedUsage()
                if let target {
                    probe = Task { [usage] in await usage.update(target, every: interval) }
                }
            }
            let detail = notice.isEmpty && target != nil ? await usage.summary() : notice
            let size = terminalSize()
            var lines = dashboardRows(rows, selected: index, width: size.width, height: size.height, notice: detail)
            for i in lines.indices where i >= 3 && i < lines.count - 2 {
                let rowIndex = max(0, index - max(1,size.height - 6) + 1) + i - 3
                if rows.indices.contains(rowIndex), let tone = TerminalColors.Tone.state(rows[rowIndex].state) {
                    lines[i] = colors.paint(lines[i], tone)
                }
            }
            let frame = lines.joined(separator: "\u{1b}[K\r\n")
            if frame != last {
                screen.draw("\u{1b}[H" + frame + "\u{1b}[J")
                last = frame
            }
            guard let key = try screen.key() else { try await Task.sleep(for: .milliseconds(75)); continue }
            if [3,4,113,81].contains(key) { return }
            guard let name = selected else { continue }
            let row = rows[index]
            let confirmed = confirmation == name && [89,121].contains(key)
            confirmation = nil
            notice = ""
            do {
                if confirmed {
                    notice = try await sendAsync(Request(command: .stop, name: name)).message
                    refresh = .now
                } else {
                    switch key {
                    case 65,107: index = max(0,index-1)
                    case 66,106: index = min(rows.count-1,index+1)
                    case 10,13:
                        guard row.state == "running" else { notice = "Start the guest first."; continue }
                        probe?.cancel()
                        await probe?.value
                        screen.close()
                        try connect(row, [], false)
                        return
                    case 112,80:
                        guard ["running","paused"].contains(row.state) else { notice = "Select a running or paused guest."; continue }
                        notice = try await sendAsync(Request(command: row.state == "paused" ? .resume : .pause, name: name)).message
                        refresh = .now
                    case 115,83:
                        confirmation = name
                        notice = "Request shutdown of \(name)? [y/N]"
                    default: break
                    }
                    selected = rows[index].machine.name
                }
            } catch {
                if key == 10 || key == 13 { throw error }
                notice = String(error.localizedDescription.filter { !$0.isNewline && !$0.isWhitespace || $0 == " " })
            }
        }
    }
}
