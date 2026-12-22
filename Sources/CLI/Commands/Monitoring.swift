import Darwin
import Foundation
import Synchronization
import SystemConfiguration
import Virtualization

/// The host resource and service information returned by the info command.
struct HostReport: Encodable {
    /// The host processor count.
    let cores: Int
    /// Physical memory in bytes.
    let memory: UInt64
    /// Whether Virtualization reports support on this host.
    let supported: Bool
    /// The daemon's capability summary.
    let service: String
}

/// One host diagnostic and the next step when it fails.
struct Check: Encodable {
    /// The check's display label.
    let name: String
    /// Whether the host passed this check.
    let ok: Bool
    /// Suggested action for a failed check.
    let remedy: String
    /// Primary IPv4 device name, when available.
    var interface: String? = nil
    /// Link MTU in bytes. This measurement cannot establish the path MTU.
    var mtu: Int? = nil
    /// Nonblocking guidance that leaves the diagnostic exit status unchanged.
    var advisory: String? = nil
    /// The service observation, kept separate from the stable check name.
    var detail: String?

    /// A preview cannot acquire or release the package installer's maintenance gate.
    static func upgrade(_ blockers: [String]?) -> Check {
        let reason = blockers?.joined(separator: " ") ?? "Check spook service status and install a matching CLI and service (0.8.2 or later)."
        return Check(name: "Upgrade readiness", ok: blockers?.isEmpty == true, remedy: reason)
    }

    /// Report only steps the service reached. Never imply that an unregistered volume matched a guest.
    static func storage(_ report: StorageInspection, path: String) -> [Check] {
        let failure = report.failure ?? "The service did not complete the storage check."
        var checks = [Check]()
        func record(_ name: String, _ ok: Bool, _ detail: String) {
            checks.append(Check(name: name, ok: ok, remedy: ok ? "" : failure, detail: detail))
        }
        record("Dedicated APFS mount", report.mountedVolume != nil, path)
        guard let volume = report.mountedVolume else { return checks }
        if let expected = report.expectedVolume {
            let matches = volume == expected
            record("Volume identity", matches, matches ? "\(volume), registered" : "\(volume), expected \(expected)")
            guard matches else { return checks }
        } else {
            record("Volume identity", true, "\(volume), no registration at this path")
        }
        record("Private Spooktacular folder", report.directoryVerified, "requires UID \(report.serviceUID), mode 700")
        guard report.directoryVerified else { return checks }
        record("Dedicated storage read access", report.readable, "spookd UID \(report.serviceUID)")
        return checks
    }

    /// Reports the host uplink without making a connection or changing network settings.
    static func uplink() -> Check {
        let key = SCDynamicStoreKeyCreateNetworkGlobalEntity(nil, kSCDynamicStoreDomainState, kSCEntNetIPv4)
        let state = SCDynamicStoreCopyValue(nil, key) as? [String: Any]
        let name = state?[kSCDynamicStorePropNetPrimaryInterface as String] as? String
        var first: UnsafeMutablePointer<ifaddrs>?
        guard let name, getifaddrs(&first) == 0, let first else {
            return uplink(interface: name, mtu: nil)
        }
        defer { freeifaddrs(first) }
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let link = entry.pointee
            guard link.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
                  String(cString: link.ifa_name) == name, let data = link.ifa_data else { continue }
            let mtu = Int(data.assumingMemoryBound(to: if_data.self).pointee.ifi_mtu)
            if mtu > 0 { return uplink(interface: name, mtu: mtu) }
        }
        return uplink(interface: name, mtu: nil)
    }

    /// Reports the measured link MTU without inferring guest connectivity from its size.
    static func uplink(interface: String?, mtu: Int?) -> Check {
        var check = Check(name: "Host IPv4 MTU", ok: true, remedy: "", interface: interface, mtu: mtu)
        if mtu == nil {
            check.advisory = "Primary interface MTU unavailable. Check guest connectivity before downloading software."
        }
        return check
    }

    /// Includes link details in human-readable output while keeping JSON fields separate.
    var summary: String {
        let details = [interface, mtu.map(String.init), detail].compactMap { $0 }.joined(separator: " ")
        let label = details.isEmpty ? name : "\(name) (\(details))"
        if let advisory { return label + " — " + advisory }
        return ok ? label : label + " — " + remedy
    }
}

extension CLI {
    /// Check the host, service and optional storage mount.
    func hostChecks(storage: String?, upgrade: Bool) throws -> [Check] {
        if let storage { try validateMountPath(storage) }
        let info = ProcessInfo.processInfo
        let service = try? send(Request(command: .info))
        #if arch(arm64)
        let native = true
        #else
        let native = false
        #endif
        var checks = [
            Check(name: "Apple Silicon", ok: native, remedy: "Use a native arm64 build."),
            Check(name: "macOS 27+", ok: info.operatingSystemVersion.majorVersion >= 27, remedy: "Upgrade the host OS."),
            Check(name: "Virtualization", ok: VZVirtualMachine.isSupported, remedy: "Use a supported Apple Silicon host."),
            Check(name: "Signed XPC", ok: service != nil, remedy: "Check spook service status as the registered operator."),
            Check(name: "Virtualization entitlement", ok: service?.virtualizationEntitled == true, remedy: "Install the signed package."),
            Check(name: "vmnet entitlement", ok: service?.vmnetEntitled == true, remedy: "Install the signed package."),
            Check(name: "VM library", ok: service?.storageWritable == true, remedy: "Check the registered storage volume and daemon version."),
            Check(name: "Storage headroom", ok: (service?.volumeFree ?? 0) >= 10*gib, remedy: "Check spook system df. Aim for at least 10 GiB free."),
            Check.uplink()
        ]
        if upgrade { checks.append(.upgrade(service?.upgradeBlockers)) }
        if let storage {
            let label = "Dedicated storage read access"
            do {
                let response = try send(Request(command: .storageCheck, storageMount: storage, detailedStorage: true))
                guard let report = response.storageInspection else {
                    throw Failure("Update the CLI and service together for detailed storage checks.")
                }
                checks += Check.storage(report, path: storage)
            } catch {
                checks.append(Check(name: label, ok: false, remedy: error.localizedDescription))
            }
        }
        return checks
    }

    /// Emit a single diagnostic report and preserve the doctor exit status.
    func reportChecks(_ checks: [Check]) throws {
        if asJSON { try json(checks) }
        else {
            for check in checks {
                let clear = check.ok && check.advisory == nil
                output(colors.paint(clear ? "✓ " : "! ", clear ? .success : .warning) + check.summary)
            }
        }
        if !checks.allSatisfy(\.ok) { throw Failure("Some diagnostic checks failed.", code: 3) }
    }

    /// Validates a finite sampling interval from 0.25 to 3,600 seconds.
    func checkInterval(_ seconds: Double) throws {
        guard seconds.isFinite, (0.25...3600).contains(seconds) else { throw Failure("Interval must be 0.25–3600 seconds.", code: 2) }
    }

    /// Produce one immediate tick, then wait between samples only after the consumer finishes rendering.
    func ticks(every seconds: Double) -> AsyncStream<Void> {
        let first = Atomic(true)
        return AsyncStream(unfolding: {
            if !first.exchange(false, ordering: .relaxed) {
                do { try await Task.sleep(for: .seconds(seconds)) } catch { return nil }
            }
            return Task.isCancelled ? nil : ()
        })
    }

    /// Refreshes the VM inventory at the specified interval, emitting one array per sample in JSON mode.
    func watch(interval: Double, all: Bool) async throws {
        for await _ in ticks(every: interval) {
            if interactiveScreen { output("\u{1b}[H\u{1b}[2J") }
            try renderMachines(await sendAsync(Request(command: .ps)).machines, network: false, all: all)
            fflush(stdout)
        }
    }

    /// Converts a duration with an s, m, h, or d suffix into seconds.
    static func duration(_ text: String?) throws -> TimeInterval? {
        guard let text else { return nil }
        guard let unit = text.last, let scale = ["s":1,"m":60,"h":3600,"d":86400][String(unit)],
              let amount = Int(text.dropLast()), (1...1_000_000).contains(amount) else {
            throw Failure("Use --since 30s, 15m, 1h or 2d.", code: 2)
        }
        return Double(amount * scale)
    }

    /// Reads the lifecycle journal, filtering by machine and age and deduplicating events when following.
    func history(_ name: String?, since: String?, follow: Bool) async throws {
        let cutoff = try Self.duration(since).map { Date().timeIntervalSinceReferenceDate - $0 } ?? -Double.infinity
        var seen = Set<UUID>()
        let format = ISO8601DateFormatter()
        for await _ in ticks(every: 1) {
            guard let events = try await sendAsync(Request(command: .events)).events else { throw Failure("Update spookd to read events.") }
            for event in events where event.date.timeIntervalSinceReferenceDate >= cutoff && (name == nil || name == event.machine) && !seen.contains(event.id) {
                if asJSON { try json(event) }
                else { output("\(format.string(from: event.date))  \(event.machine.isEmpty ? "host" : event.machine)  \(event.action)  \(event.outcome)") }
            }
            fflush(stdout)
            if !follow { break }
            seen = Set(events.map(\.id))
        }
    }
}
