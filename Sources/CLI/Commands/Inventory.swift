import Foundation
import Virtualization

extension CLI {
    /// Reports host resources, virtualization support, and daemon availability.
    func hostInfo() throws {
        let host = ProcessInfo.processInfo
        let virtualization = VZVirtualMachine.isSupported
            ? colors.paint("supported", .success) : colors.paint("unavailable", .error)
        if asJSON {
            let service = try send(Request(command: .info))
            try json(HostReport(cores: host.processorCount, memory: host.physicalMemory,
                                supported: VZVirtualMachine.isSupported, service: service.message))
            return
        }
        output("""
        Spooktacular \(spookVersion) · Spooky Labs
        Host             arm64, \(host.operatingSystemVersionString)
        CPU cores        \(host.processorCount)
        Memory           \(host.physicalMemory / gib) GiB
        Virtualization   \(virtualization)
        """)
        do { output(colors.serviceStatus(try send(Request(command: .info)).message)) }
        catch { message("Service          \(error.localizedDescription)", .error) }
    }

    /// Displays machine or network inventory, optionally including stopped guests.
    func listMachines(network: Bool, all: Bool) throws {
        try renderMachines(send(Request(command: .ps)).machines, network: network, all: all)
    }

    /// Renders a completed inventory using the same filters for snapshots and watches.
    func renderMachines(_ machines: [Status], network: Bool, all: Bool) throws {
        let rows = machines.filter { all || $0.isActive }
        if asJSON { try json(rows); return }
        if network {
            table([["NAME", "MODE", "GROUP / POLICY", "ATTACHMENT", "SUBNET", "RESERVED IP", "MAC", "MANAGEMENT IP", "DENIED"]] + rows.map {
                let m = $0.machine
                return [m.name, m.mode.rawValue, m.network?.policy?.name ?? m.network?.group ?? "—", $0.networkState ?? "—", m.cidr ?? "—", m.addressLabel, m.mode == .none ? "—" : m.mac,
                        m.management?.ip ?? "—", $0.traffic.map { String($0.denied) } ?? "—"]
            })
        } else {
            table([["NAME", "OS", "STATE", "CPUS", "MEMORY", "RESERVED IP"]] + rows.map {
                let m = $0.machine
                return [m.name, m.guest.rawValue, $0.state, String(m.cpus), "\(m.memory / gib)G", m.addressLabel]
            })
        }
    }
}
