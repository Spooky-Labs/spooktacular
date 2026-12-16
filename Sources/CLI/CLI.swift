import Foundation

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

    func inspect(_ name: String) throws -> Status {
        guard let status = try send(Request(command: .inspect, name: name)).machines.first else {
            throw Failure("No machine details returned.")
        }
        return status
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
            try hostInfo(&args)
        case "image", "service":
            guard try args.next() == (command == "image" ? "pull" : "status") else { throw Failure("See spook --help.") }
            try args.end()
            let response = try send(Request(command: command == "image" ? .image : .info))
            output(command == "image" ? response.message : colors.serviceStatus(response.message))
        case "network", "ps":
            try listMachines(command, &args)
        case "template", "snapshot":
            try manageStorage(command, &args)
        case "create":
            let name = try args.next()
            try create(name, &args)
        case "ip", "inspect", "ssh", "exec":
            try accessMachine(command, &args)
        case "account":
            try addAccount(&args)
        case "wait", "provision":
            try waitOrProvision(command, &args)
        case "run", "restart":
            try startMachine(command, &args)
        case "stop", "pause", "resume", "rm":
            try controlMachine(command, &args)
        default: throw Failure("Unknown command '\(command)'. See spook --help.")
        }
    }
}
