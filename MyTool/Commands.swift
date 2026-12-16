import Foundation
import Virtualization

let help = """
spook \(spookVersion) · Spooky Labs

Usage
  spook [--color auto|always|never] COMMAND [OPTIONS]
  spook --help | --version

Commands
  spook info                          Host and service capabilities
  spook service status                Check the local daemon
  spook image pull                    Cache Apple's latest compatible IPSW
  spook create NAME [--ipsw FILE]     Install macOS 27+ (latest by default)
  spook create NAME --os linux --image FILE
                                      Import an SSH-ready ARM64 EFI raw disk
  spook template create TEMPLATE --from NAME
  spook template list | template rm TEMPLATE --yes
  spook create NAME --from TEMPLATE [--ephemeral]
  spook snapshot create NAME LABEL | snapshot list NAME
  spook snapshot restore NAME LABEL --yes | snapshot rm NAME LABEL --yes
  spook run NAME [--wait] [--timeout SECONDS] [--password-stdin] [--setup FILE]
  spook wait NAME [--timeout SECONDS]
  spook account add NAME --user USER --password-stdin
                                      Read guest admin password then new password
  spook provision NAME [--password-stdin] [--timeout SECONDS]
                                      Retry SSH public-key setup
  spook ps [-a | --all] [--json]      Active machines, or all with -a
  spook inspect NAME                  Configuration and runtime state as JSON
  spook network list [--json]         Reserved private networks
  spook ip NAME                       Reserved address
  spook ssh NAME                      Connect with OpenSSH
  spook exec NAME -- COMMAND          Run a remote shell command over SSH
  spook pause NAME | resume NAME      Pause or resume execution
  spook stop NAME [--ssh | --force]   Request shutdown, use guest sudo, or cut power
  spook restart NAME [--ssh | --force] [--wait] [--timeout SECONDS] [--setup FILE]
                                      Stop and boot again
  spook rm NAME [--yes]               Permanently delete a stopped machine

Create options
  --cpus N    --memory 8G    --disk 64G (macOS)    --user developer

  --full-name NAME    --auto-login    --no-remote-login    --ssh-key PUBLIC_KEY_FILE
  --ephemeral removes the VM and its snapshots on clean shutdown or explicit power-off.
  --ssh-key waits for SSH on first boot and accepts the first host key for this VM.

macOS first boot prompts for a guest password. For unattended startup, pipe
one line from a secret store to spook run NAME --password-stdin.
Linux imports keep their existing users and disk size. Use --user to select the Linux SSH account.

Output
  --color auto (default) uses terminal colors unless NO_COLOR is set or TERM=dumb.
  --color always forces color. --color never disables it. JSON and IPs stay plain.
  See man spook for examples, first boot, networking and troubleshooting.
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

struct CLI {
    var colors = TerminalColors()
    var transport: (Request, FileHandle?) throws -> Response = sendRequest
    var output: (String) -> Void = { Swift.print($0) }
    var readPassword: (Bool) throws -> String = guestPassword
    var connect: (Status, [String], Bool) throws -> Void = ssh
    var authorize: (Machine, String) throws -> Void = GuestShell.system.installKeys
    var createAccount: (Machine, String, String, String) throws -> Void = GuestShell.system.addAccount
    var setupScript: (FileHandle, Machine) throws -> Void = GuestShell.system.runSetup
    var portReady: (String) throws -> Bool = probeSSH

    func send(_ request: Request, image: FileHandle? = nil) throws -> Response {
        try transport(request, image)
    }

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

    func create(_ name: String, _ args: inout Arguments) throws {
        var request = Request(command: .create, name: name)
        guard let guest = Guest(rawValue: try args.option("--os") ?? "macos") else { throw Failure("Choose macos or linux.") }
        request.guest = guest
        request.source = try args.option("--from")
        request.ephemeral = args.flag("--ephemeral")
        let user = try args.option("--user")
        request.user = user ?? "developer"
        let fullName = try args.option("--full-name")
        let auto = args.flag("--auto-login")
        let remote = !args.flag("--no-remote-login")
        var keys = [String]()
        while let path = try args.option("--ssh-key") { keys.append(try publicKey(path)) }
        if fullName != nil || auto || !remote || !keys.isEmpty || (request.source != nil && user != nil) {
            guard guest == .macos, remote || keys.isEmpty else { throw Failure("Account options require macOS. SSH keys require Remote Login.") }
            request.account = Account(fullName: fullName, remoteLogin: remote, autoLogin: auto, keys: keys)
        }
        if let value = try args.option("--cpus") {
            guard let n = Int(value), n > 0 else { throw Failure("CPU count must be positive.") }
            request.cpus = n
        }
        request.memory = try args.size("--memory")
        request.disk = try args.size("--disk")
        let path = try args.option(guest == .macos ? "--ipsw" : "--image")
        try args.end()
        if request.source != nil && (guest != .macos || path != nil || request.disk != nil) {
            throw Failure("Templates inherit disk and OS. Omit --os, --ipsw, --image and --disk.")
        }
        if guest == .linux && (path == nil || request.disk != nil) {
            throw Failure("Use --image with an installed ARM64 EFI disk and omit --disk.")
        }
        let image = try path.map { try FileHandle(forReadingFrom: URL(fileURLWithPath: $0)) }
        if request.source == nil { message(guest == .macos ? "Installing macOS for \(name)…" : "Importing \(name)…", .progress) }
        message(try send(request, image: image).message)
    }

    mutating func run(_ arguments: [String]) throws {
        var args = Arguments(values: arguments)
        colors.mode = .auto
        colors.mode = try args.colorMode()
        guard !args.values.isEmpty else { showHelp(); return }
        let command = try args.next()
        switch command {
        case "help", "--help", "-h": try args.end(); showHelp()
        case "version", "--version": try args.end(); output("spook \(spookVersion) · Spooky Labs")
        case "info":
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
        case "image", "service":
            guard try args.next() == (command == "image" ? "pull" : "status") else { throw Failure("See spook --help.") }
            try args.end()
            let response = try send(Request(command: command == "image" ? .image : .info))
            output(command == "image" ? response.message : colors.serviceStatus(response.message))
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
        case "template", "snapshot":
            let verb = try args.next()
            var request: Request
            switch (command, verb) {
            case ("template", "list"): request = Request(command: .templateList)
            case ("template", "create"):
                let label = try args.next()
                guard let vm = try args.option("--from") else { throw Failure("Specify --from NAME.") }
                request = Request(command: .templateCreate, name: vm, source: label)
            case ("template", "rm"): request = Request(command: .templateRemove, name: try args.next())
            case ("snapshot", "list"): request = Request(command: .snapshotList, name: try args.next())
            case ("snapshot", "create"), ("snapshot", "restore"), ("snapshot", "rm"):
                let action: Request.Command = verb == "create" ? .snapshotCreate : verb == "restore" ? .snapshotRestore : .snapshotRemove
                request = Request(command: action, name: try args.next(), source: try args.next())
            default: throw Failure("Unknown \(command) action. See spook --help.")
            }
            if verb == "rm" || verb == "restore" {
                guard args.flag("--yes") else { throw Failure("Confirm destructive operation with --yes.") }
                request.force = true
            }
            try args.end()
            let response = try send(request)
            if verb == "list" { output(response.message) }
            else { message(response.message) }
        case "create": let name = try args.next(); try create(name, &args)
        case "ip", "inspect", "ssh", "exec":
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
        case "account":
            guard try args.next() == "add" else { throw Failure("Use spook account add NAME --user USER --password-stdin.") }
            let name = try args.next()
            guard let user = try args.option("--user"), args.flag("--password-stdin") else {
                throw Failure("Supply --user and pipe the admin and new passwords on separate lines with --password-stdin.")
            }
            try args.end()
            let status = try inspect(name)
            guard status.state == "running" else { throw Failure("Start the guest first.") }
            try createAccount(status.machine, user, readPassword(true), readPassword(true))
            message("Created standard account \(user) on \(status.machine.name).")
        case "wait", "provision":
            let name = try args.next()
            let timeout = try args.timeout()
            let piped = command == "provision" && args.flag("--password-stdin")
            try args.end()
            let machine = try inspect(name).machine
            try waitForSSH(machine, timeout: timeout)
            if command == "provision" {
                try authorize(machine, try readPassword(piped))
                message("Installed SSH public keys.")
            } else { message("Guest SSH port is reachable.") }
        case "run", "restart":
            let name = try args.next()
            let setup = try args.option("--setup").map { try FileHandle(forReadingFrom: URL(fileURLWithPath: $0)) }
            let wait = args.flag("--wait") || setup != nil
            let timeout = try args.timeout()
            let passwordFromInput = command == "run" && args.flag("--password-stdin")
            let force = command == "restart" && args.flag("--force")
            let viaSSH = command == "restart" && !force && args.flag("--ssh")
            try args.end()
            let status = try inspect(name)
            if wait && status.machine.account?.remoteLogin == false { throw Failure("Remote Login is disabled.") }
            if setup != nil && status.machine.firstBoot && status.machine.account?.keys.isEmpty != false {
                throw Failure("First-boot setup requires an SSH public key. Create the VM with --ssh-key.")
            }
            if command == "restart" && status.state != "stopped" {
                guard status.machine.ephemeral != true else { throw Failure("Restart would delete this ephemeral VM.") }
                try shutdown(name, force: force, viaSSH: viaSSH)
            }
            var request = Request(command: .run, name: name)
            if status.machine.firstBoot {
                let secret = try readPassword(passwordFromInput)
                if status.machine.account?.keys.isEmpty == false && secret.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) {
                    throw Failure("SSH provisioning requires a printable password.")
                }
                request.password = secret
            } else if passwordFromInput {
                throw Failure("--password-stdin is only valid for the first macOS boot.")
            }
            message(try send(request).message)
            if let secret = request.password, status.machine.account?.keys.isEmpty == false {
                try waitForSSH(status.machine, timeout: timeout)
                try authorize(status.machine, secret)
                message("Installed SSH public keys.")
            } else if wait {
                try waitForSSH(status.machine, timeout: timeout)
                message("Guest SSH port is reachable.")
            }
            if let setup { try setupScript(setup, status.machine) }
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
                    message("Permanently delete \(name), its disk and its snapshots? Type the machine name to confirm.", .warning)
                    guard isatty(STDIN_FILENO) == 1, readLine() == name else { throw Failure("Removal cancelled.") }
                    request.force = true
                }
            }
            try args.end()
            message(try send(request).message, command == "pause" ? .warning : .success)
        default: throw Failure("Unknown command '\(command)'. See spook --help.")
        }
    }
}
