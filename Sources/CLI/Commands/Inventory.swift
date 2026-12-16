import Foundation
import Virtualization

extension CLI {
    func hostInfo(_ args: inout Arguments) throws {
        try args.end()
        let host = ProcessInfo.processInfo
        let virtualization = VZVirtualMachine.isSupported
            ? colors.paint("supported", .success) : colors.paint("unavailable", .error)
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

    func listMachines(_ command: String, _ args: inout Arguments) throws {
        let network = command == "network"
        if network && args.values.first != "list" { throw Failure("Use spook network list.") }
        if network { _ = try args.next() }
        let all = network || args.flag("-a") || args.flag("--all")
        let asJSON = args.flag("--json")
        try args.end()
        let rows = try send(Request(command: .ps)).machines.filter { all || $0.state != "stopped" }
        if asJSON { try json(rows); return }
        if network {
            table([["NAME", "MODE", "SUBNET", "RESERVED IP", "MAC"]] + rows.map {
                [$0.machine.name, "shared", $0.machine.subnet + ".0/24", $0.machine.ip, $0.machine.mac]
            })
        } else {
            table([["NAME", "OS", "STATE", "CPUS", "MEMORY", "RESERVED IP"]] + rows.map {
                let m = $0.machine
                return [m.name, m.guest.rawValue, $0.state, String(m.cpus), "\(m.memory / gib)G", m.ip]
            })
        }
    }

    func accessMachine(_ command: String, _ args: inout Arguments) throws {
        let name = try args.next()
        if command == "exec" {
            guard try args.next() == "--", !args.values.isEmpty else { throw Failure("Use spook exec NAME -- COMMAND.") }
        } else { try args.end() }
        let status = try inspect(name)
        switch command {
        case "ip": output(status.machine.ip)
        case "inspect": try json(status)
        default: try connect(status, args.values, false)
        }
    }
}
