import Foundation

struct Usage: Codable {
    let cpuPercent: Double
    let memoryUsedBytes: UInt64
    let diskUsedBytes: UInt64
    let receivedBytes: UInt64
    let sentBytes: UInt64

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

    static func read(_ machine: Machine) async throws -> Usage {
        let result = try await Remote.ssh(machine, command: probe, timeout: 15, capture: true)
        guard result.exitCode == 0 else { throw Failure("SSH or guest probe failed.") }
        return try Usage(line: result.stdout ?? "")
    }

    // These probes require a trusted host key and key-based login. No guest agent or sudo.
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

struct GuestReading: Codable {
    let name: String
    let state: String
    let virtualCPUs: Int
    let assignedBytes: UInt64
    let uptimeSeconds: Int?
    var usage: Usage?
    var error: String?
}

struct Sample: Codable {
    let date: Date
    let hostCPUs: Int
    let hostMemoryBytes: UInt64
    let loadAverage1m: Double?
    let guests: [GuestReading]
}

extension CLI {
    func stats(_ options: Spook.Stats) async throws {
        for await _ in ticks(every: options.interval) {
            let rows = try send(Request(command: .ps)).machines
            let host = ProcessInfo.processInfo
            var load = 0.0
            let average = getloadavg(&load, 1) == 1 ? load : nil
            var guests: [GuestReading] = []
            for row in rows {
                let machine = row.machine
                var item = GuestReading(name: machine.name, state: row.state, virtualCPUs: machine.cpus,
                                        assignedBytes: machine.memory, uptimeSeconds: row.uptime)
                if options.guest && row.state == "running" {
                    do {
                        item.usage = try await Usage.read(machine)
                    } catch {
                        try Task.checkCancellation()
                        item.error = "Metrics unavailable. Check trusted SSH login and guest tools."
                    }
                }
                guests.append(item)
            }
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
    var uptime: Int? { startedAt.map { max(0,Int(-$0.timeIntervalSinceNow)) } }
}
