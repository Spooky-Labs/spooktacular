import Foundation

/// The allocation and uptime for one guest.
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
    /// Reports allocations and host load, using the service inventory.
    func stats(_ options: Spook.Stats) async throws {
        for await _ in ticks(every: options.interval) {
            let rows = try await sendAsync(Request(command: .ps)).machines
            let host = ProcessInfo.processInfo
            var load = 0.0
            let average = getloadavg(&load, 1) == 1 ? load : nil
            let guests = rows.map { row in
                GuestReading(name: row.machine.name, state: row.state, virtualCPUs: row.machine.cpus,
                             assignedBytes: row.machine.memory, uptimeSeconds: row.uptime)
            }
            let sample = Sample(date: Date(), hostCPUs: host.processorCount, hostMemoryBytes: host.physicalMemory,
                                loadAverage1m: average, guests: guests)
            if asJSON { try json(sample) }
            else {
                if options.watch && interactiveScreen { output("\u{1b}[H\u{1b}[2J") }
                output("Host   \(sample.hostCPUs) CPUs   \(formatSize(sample.hostMemoryBytes))   1m load \(average.map { String(format: "%.2f", $0) } ?? "—")")
                let columns = ["VM","STATE","VCPUS","ASSIGNED","UPTIME"]
                var body = [columns]
                for item in guests {
                    let cells = [item.name, item.state, String(item.virtualCPUs), formatSize(item.assignedBytes),
                                 item.uptimeSeconds.map { "\($0)s" } ?? "—"]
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
