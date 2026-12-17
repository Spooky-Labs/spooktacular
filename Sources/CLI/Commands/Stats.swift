import Foundation

/// Guest-side measurements collected over authenticated SSH.
struct Usage: Codable, Sendable {
    /// Combined CPU utilization on a scale from zero to 100.
    let cpuPercent: Double
    /// Guest memory in use, in bytes.
    let memoryUsedBytes: UInt64
    /// Bytes in use on the guest's root filesystem.
    let diskUsedBytes: UInt64
    /// Cumulative bytes received across sampled network interfaces.
    let receivedBytes: UInt64
    /// Cumulative bytes transmitted across sampled network interfaces.
    let sentBytes: UInt64

    /// Parses one five-field probe result and rejects incomplete or out-of-range data.
    init(line: String) throws {
        let fields = line.split(whereSeparator: \.isWhitespace)
        guard fields.count == 5, let cpu = Double(fields[0]), (0...100).contains(cpu),
              let memory = UInt64(fields[1]), let disk = UInt64(fields[2]),
              let rx = UInt64(fields[3]), let tx = UInt64(fields[4]) else {
            throw Failure("Guest returned incomplete resource counters.")
        }
        cpuPercent = cpu
        memoryUsedBytes = memory
        diskUsedBytes = disk
        receivedBytes = rx
        sentBytes = tx
    }

    /// Runs the read-only guest probe with a 15-second deadline.
    static func read(_ machine: Machine) async throws -> Usage {
        let result = try await Remote.ssh(machine, command: probe, timeout: 15, output: .metrics)
        guard result.exitCode == 0 else { throw Failure("SSH or guest probe failed.") }
        return try Usage(line: result.stdout ?? "")
    }

    // These probes require a trusted host key and key-based login. No guest agent or sudo.
    /// The shell script for reading macOS or Linux counters without administrator privileges.
    static let probe = #"""
    set -eu
    export LC_ALL=C PATH=/usr/bin:/usr/sbin:/bin:/sbin
    disk=$(df -Pk / | awk 'NR==2 {printf "%.0f", $3*1024}')
    case $(uname -s) in
      Darwin)
        cpu=$(top -l 2 -s 1 -n 0 | awk '/^CPU usage/ { idle=$7 } END {if (idle!="") print 100-idle}')
        mem=$(vm_stat | awk 'NR==1 {size=$8} /^Pages (active|wired down):|^Pages occupied by compressor:/ {n+=$NF} END {if(size>0) printf "%.0f", n*size}')
        net=$(netstat -ibn | awk '$3 ~ /^<Link/ && $1 !~ /^lo/ {rx+=$7;tx+=$10} END {printf "%.0f %.0f",rx,tx}')
        ;;
      Linux)
        cpu=$( (head -1 /proc/stat; sleep 1; head -1 /proc/stat) | awk '{total=0; for(i=2;i<=9;i++)total+=$i; idle=$5+$6} NR==1 {t=total;v=idle} END {if(total>t) printf "%.2f",100*(1-(idle-v)/(total-t))}')
        mem=$(awk '/^MemTotal:/ {t=$2} /^MemAvailable:/ {a=$2} END {if(t && a) printf "%.0f",(t-a)*1024}' /proc/meminfo)
        net=$(awk 'NR>2 && $1!="lo:" {rx+=$2;tx+=$10} END {printf "%.0f %.0f",rx,tx}' /proc/net/dev)
        ;;
      *) exit 1 ;;
    esac
    printf '%s %s %s %s\n' "$cpu" "$mem" "$disk" "$net"
    """#
}

/// The allocation and optional live counters for one guest.
struct GuestReading: Codable, Sendable {
    /// The guest name.
    let name: String
    /// The lifecycle state at sampling time.
    let state: String
    /// The number of configured virtual processors.
    let virtualCPUs: Int
    /// Allocated RAM in bytes.
    let assignedBytes: UInt64
    /// Whole seconds since startup, when known.
    let uptimeSeconds: Int?
    /// In-guest resource counters if the requested probe succeeded.
    var usage: Usage?
    /// The guest-specific sampling failure, if any.
    var error: String?

    /// Samples up to two running guests at a time, returning all rows in inventory order.
    ///
    /// Only the parent mutates the snapshot. A guest failure is local to its row,
    /// while cancellation discards the unfinished snapshot and stops new probes.
    static func collect(_ rows: [Status], includeUsage: Bool,
                        probe: @escaping @Sendable (Machine) async throws -> Usage = Usage.read) async throws -> [Self] {
        try Task.checkCancellation()
        var readings = rows.map { row in
            Self(name: row.machine.name, state: row.state, virtualCPUs: row.machine.cpus,
                 assignedBytes: row.machine.memory, uptimeSeconds: row.uptime)
        }
        guard includeUsage else { return readings }
        try await withThrowingTaskGroup(of: (Int, Self).self) { group in
            let running = rows.indices.filter { rows[$0].state == "running" }
            for (position, index) in running.enumerated() {
                if position >= 2, let (finished, reading) = try await group.next() {
                    readings[finished] = reading
                }
                let machine = rows[index].machine
                let initial = readings[index]
                guard group.addTaskUnlessCancelled(operation: {
                    try Task.checkCancellation()
                    var reading = initial
                    do {
                        reading.usage = try await probe(machine)
                    } catch {
                        try Task.checkCancellation()
                        reading.error = "Metrics unavailable. Check trusted SSH login and guest tools."
                    }
                    return (index, reading)
                }) else { throw CancellationError() }
            }
            for try await (finished, reading) in group {
                readings[finished] = reading
            }
        }
        try Task.checkCancellation()
        return readings
    }
}

/// One host and guest statistics snapshot.
struct Sample: Codable {
    /// The host time of the sample.
    let date: Date
    /// The number of host processors available.
    let hostCPUs: Int
    /// The host's physical RAM in bytes.
    let hostMemoryBytes: UInt64
    /// The one-minute host load average, when available.
    let loadAverage1m: Double?
    /// Machine readings for the current sample.
    let guests: [GuestReading]
}

extension CLI {
    /// Reports allocations and host load, optionally collecting per-guest usage over SSH.
    func stats(_ options: Spook.Stats) async throws {
        for await _ in ticks(every: options.interval) {
            let rows = try await sendAsync(Request(command: .ps)).machines
            let host = ProcessInfo.processInfo
            var load = 0.0
            let average = getloadavg(&load, 1) == 1 ? load : nil
            let guests = try await GuestReading.collect(rows, includeUsage: options.guest)
            let sample = Sample(date: Date(), hostCPUs: host.processorCount, hostMemoryBytes: host.physicalMemory,
                                loadAverage1m: average, guests: guests)
            if asJSON { try json(sample) }
            else {
                if options.watch && interactiveScreen { output("\u{1b}[H\u{1b}[2J") }
                output("Host   \(sample.hostCPUs) CPUs   \(formatSize(sample.hostMemoryBytes))   1m load \(average.map { String(format: "%.2f", $0) } ?? "—")")
                var columns = ["VM","STATE","VCPUS","ASSIGNED","UPTIME"]
                if options.guest { columns += ["CPU","USED","DISK","RX","TX"] }
                var body = [columns]
                for item in guests {
                    var cells = [item.name, item.state, String(item.virtualCPUs), formatSize(item.assignedBytes),
                                 item.uptimeSeconds.map { "\($0)s" } ?? "—"]
                    if let u = item.usage {
                        cells += [String(format: "%.1f%%",u.cpuPercent), formatSize(u.memoryUsedBytes),
                                  formatSize(u.diskUsedBytes), formatSize(u.receivedBytes), formatSize(u.sentBytes)]
                    } else if options.guest { cells += Array(repeating: "—", count: 5) }
                    if let error = item.error { diagnostics?("\(item.name)  \(error)") }
                    body.append(cells)
                }
                table(body)
            }
            fflush(stdout)
            if !options.watch { break }
        }
    }
}

extension Status {
    /// Elapsed whole seconds since the current boot, or nil if no start time is known.
    var uptime: Int? { startedAt.map { max(0,Int(-$0.timeIntervalSinceNow)) } }
}
