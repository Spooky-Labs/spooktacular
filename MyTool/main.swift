import Foundation
import Virtualization

let help = """
spook \(spookVersion) · Spooky Labs

Usage
  spook info                          Host and service capabilities
  spook service status                Check the local daemon
  spook image pull                    Cache Apple's latest compatible IPSW
  spook create NAME [--ipsw FILE]     Install macOS 27+ (latest by default)
  spook create NAME --os linux --image FILE
                                      Import an SSH-ready ARM64 EFI raw disk
  spook run NAME [--wait]             Boot in background, optionally wait for TCP 22
  spook ps [-a] [--json]              Active machines, or all with -a
  spook inspect NAME                  Configuration and runtime state as JSON
  spook network list                  Reserved private networks
  spook ip NAME                       Reserved address
  spook ssh NAME                      Connect with OpenSSH
  spook exec NAME -- COMMAND          Run a remote shell command over SSH
  spook pause NAME | resume NAME      Pause or resume execution
  spook stop NAME [--ssh | --force]   Request shutdown, use guest sudo, or cut power
  spook restart NAME [--ssh | --force] [--wait]
                                      Stop and boot again
  spook rm NAME [--yes]               Permanently delete a stopped machine

Create options
  --cpus N    --memory 8G    --disk 64G (macOS)    --user developer

macOS first boot prompts for a guest password. For unattended startup, pipe
one line from a secret store to spook run NAME --password-stdin.
Linux imports keep their existing users and disk size. Use --user to select the Linux SSH account.
"""

struct Arguments {
    var values: [String]

    mutating func flag(_ name: String) -> Bool {
        guard let i = values.firstIndex(of: name) else { return false }
        values.remove(at: i)
        return true
    }

    mutating func option(_ name: String) throws -> String? {
        guard let i = values.firstIndex(of: name) else { return nil }
        values.remove(at: i)
        guard i < values.count, !values[i].hasPrefix("-") else { throw Failure("Missing value for \(name).") }
        return values.remove(at: i)
    }

    mutating func size(_ key: String) throws -> UInt64? {
        guard let value = try option(key) else { return nil }
        guard value.uppercased().hasSuffix("G"), let n = UInt64(value.dropLast()),
              n > 0, n <= UInt64(Int64.max) / gib else { throw Failure("Use whole GiB for \(key), e.g. 8G.") }
        return n * gib
    }

    mutating func next() throws -> String {
        guard !values.isEmpty else { throw Failure("Missing argument. See spook --help.") }
        return values.removeFirst()
    }

    func end() throws {
        if let extra = values.first { throw Failure("Unexpected argument '\(extra)'. See spook --help.") }
    }
}

func json<T: Encodable>(_ item: T) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    print(String(decoding: try encoder.encode(item), as: UTF8.self))
}

func table(_ rows: [[String]]) {
    guard let first = rows.first else { return }
    let widths = first.indices.map { index in rows.map { $0[index].count }.max() ?? 0 }
    for row in rows {
        print(row.enumerated().map { index, value in
            index == row.count - 1 ? value : value.padding(toLength: widths[index], withPad: " ", startingAt: 0)
        }.joined(separator: "  "))
    }
}

func password() throws -> String {
    func readSecret(_ prompt: String) throws -> String {
        var buffer = [CChar](repeating: 0, count: 1024)
        defer { buffer.withUnsafeMutableBytes { _ = memset_s($0.baseAddress, $0.count, 0, $0.count) } }
        guard readpassphrase(prompt, &buffer, buffer.count, RPP_REQUIRE_TTY) != nil, buffer[0] != 0 else {
            throw Failure("First boot needs a nonempty guest password and an interactive terminal.")
        }
        return String(cString: buffer)
    }
    let secret = try readSecret("New guest password: ")
    guard try readSecret("Confirm guest password: ") == secret else { throw Failure("Passwords differ.") }
    return secret
}

func create(_ name: String, _ args: inout Arguments) throws {
    var request = Request(command: .create, name: name)
    guard let guest = Guest(rawValue: try args.option("--os") ?? "macos") else { throw Failure("Choose macos or linux.") }
    request.guest = guest
    request.user = try args.option("--user") ?? "developer"
    if let value = try args.option("--cpus") {
        guard let n = Int(value), n > 0 else { throw Failure("CPU count must be positive.") }
        request.cpus = n
    }
    request.memory = try args.size("--memory")
    request.disk = try args.size("--disk")
    let path = try args.option(guest == .macos ? "--ipsw" : "--image")
    try args.end()
    if guest == .linux && (path == nil || request.disk != nil) {
        throw Failure("Use --image with an installed ARM64 EFI disk and omit --disk.")
    }
    let image = try path.map { try FileHandle(forReadingFrom: URL(fileURLWithPath: $0)) }
    print(guest == .macos ? "Installing macOS for \(name)…" : "Importing \(name)…")
    print(try send(request, image: image).message)
}

func main() throws {
    var args = Arguments(values: Array(CommandLine.arguments.dropFirst()))
    guard !args.values.isEmpty else { print(help); return }
    let command = try args.next()
    switch command {
    case "help", "--help", "-h": print(help)
    case "version", "--version": print("spook \(spookVersion) · Spooky Labs")
    case "info":
        try args.end()
        let host = ProcessInfo.processInfo
        print("""
        Spooktacular \(spookVersion) · Spooky Labs
        Host             arm64, \(host.operatingSystemVersionString)
        CPU cores        \(host.processorCount)
        Memory           \(host.physicalMemory / gib) GiB
        Virtualization   \(VZVirtualMachine.isSupported ? "supported" : "unavailable")
        """)
        do { print(try send(Request(command: .info)).message) }
        catch { print("Service          \(error.localizedDescription)") }
    case "image", "service":
        guard try args.next() == (command == "image" ? "pull" : "status") else { throw Failure("See spook --help.") }
        try args.end()
        print(try send(Request(command: command == "image" ? .image : .info)).message)
    case "network", "ps":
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
    case "create": let name = try args.next(); try create(name, &args)
    case "ip", "inspect", "ssh", "exec":
        let name = try args.next()
        if command == "exec" {
            guard try args.next() == "--", !args.values.isEmpty else { throw Failure("Use spook exec NAME -- COMMAND.") }
        } else { try args.end() }
        let status = try inspect(name)
        switch command {
        case "ip": print(status.machine.ip)
        case "inspect": try json(status)
        default: try ssh(status, command: args.values)
        }
    case "run", "restart":
        let name = try args.next()
        let wait = args.flag("--wait")
        let passwordFromInput = command == "run" && args.flag("--password-stdin")
        let force = command == "restart" && args.flag("--force")
        let viaSSH = command == "restart" && !force && args.flag("--ssh")
        try args.end()
        let status = try inspect(name)
        if command == "restart" && status.state != "stopped" {
            try shutdown(name, force: force, viaSSH: viaSSH)
        }
        var request = Request(command: .run, name: name)
        if status.machine.firstBoot {
            if passwordFromInput {
                guard isatty(STDIN_FILENO) == 0, let secret = readLine(), !secret.isEmpty else {
                    throw Failure("Pipe the new guest password on standard input.")
                }
                request.password = secret
            } else {
                request.password = try password()
            }
        } else if passwordFromInput {
            throw Failure("--password-stdin is only valid for the first macOS boot.")
        }
        print(try send(request).message)
        if wait { try waitForSSH(status.machine); print("Guest SSH port is reachable.") }
    case "stop", "pause", "resume", "rm":
        let name = try args.next()
        var request = Request(command: Request.Command(rawValue: command)!, name: name)
        if command == "stop" {
            let force = args.flag("--force")
            let viaSSH = !force && args.flag("--ssh")
            try args.end()
            try shutdown(name, force: force, viaSSH: viaSSH)
            return
        }
        if command == "rm" {
            request.force = args.flag("--yes")
            try args.end()
            if !request.force {
                print("Permanently delete \(name) and its disk? Type the machine name to confirm.")
                guard isatty(STDIN_FILENO) == 1, readLine() == name else { throw Failure("Removal cancelled.") }
                request.force = true
            }
        }
        try args.end()
        print(try send(request).message)
    default: throw Failure("Unknown command '\(command)'. See spook --help.")
    }
}

do { try main() }
catch {
    FileHandle.standardError.write(Data("spook: \(error.localizedDescription)\n".utf8))
    exit(1)
}
