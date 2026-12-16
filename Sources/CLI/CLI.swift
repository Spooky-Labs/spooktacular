import Foundation
import ArgumentParser

struct CLI {
    var colors = TerminalColors()
    var transport: (Request, FileHandle?) throws -> Response = { try sendRequest($0, image: $1) }
    var output: (String) -> Void = { Swift.print($0) }
    var readPassword: (Bool) throws -> String = guestPassword
    var connect: (Status, [String], Bool) throws -> Void = ssh
    var authorize: (Machine, String) throws -> Void = GuestShell.system.installKeys
    var createAccount: (Machine, String, String, String) throws -> Void = GuestShell.system.addAccount
    var setupScript: (FileHandle, Machine) throws -> Void = GuestShell.system.runSetup
    var sshReady: (String, DispatchTime) throws -> Bool = probeSSH

    func send(_ request: Request, image: FileHandle? = nil) throws -> Response {
        if verbose { diagnostics?("spook → spookd  \(request.command.rawValue)") }
        let response = try transport(request, image)
        guard (response.protocolVersion ?? 1) == 1 else {
            throw Failure("Incompatible service protocol. Update the CLI and daemon together.")
        }
        return response
    }

    func inspect(_ name: String) throws -> Status {
        guard let status = try send(Request(command: .inspect, name: name)).machines.first else {
            throw Failure("No machine details returned.")
        }
        return status
    }


    var diagnostics: ((String) -> Void)?
    var settings = Settings()
    var quiet = false
    var verbose = false
    var noInput = false
    var asJSON = false
    var dryRun = false
    var pending: (() async throws -> Void)?

    mutating func run(_ arguments: [String]) throws {
        guard let action = try parse(arguments) else { return }
        let cli = self
        switch action {
        case is Spook.Info: try hostInfo()
        case is Spook.Doctor: try doctor()
        case is Spook.StatusCommand:
            let report = try send(Request(command: .info))
            if asJSON { try json(report) } else { output(colors.serviceStatus(report.message)) }
        case is Spook.Pull: try install(Request(command: .image))
        case let a as Spook.Create: try create(a)
        case let a as Spook.Run:
            try startMachine(a.name, wait: a.wait, setupPath: a.setup, seconds: a.timeout, piped: a.passwordStdin)
        case let a as Spook.Restart:
            try startMachine(a.name, wait: a.wait, setupPath: a.setup, seconds: a.timeout,
                             restart: true, force: a.force, viaSSH: a.ssh)
        case let a as Spook.Stop:
            try controlMachine(.stop, a.name, force: a.force, viaSSH: a.ssh)
        case let a as Spook.Pause: try controlMachine(.pause, a.name)
        case let a as Spook.Resume: try controlMachine(.resume, a.name)
        case let a as Spook.Rm: try controlMachine(.rm, a.name, force: a.yes)
        case let a as Spook.Add: try addAccount(a)
        case let a as Spook.Wait: try waitOrProvision(a.name, seconds: a.timeout)
        case let a as Spook.Provision: try waitOrProvision(a.name, seconds: a.timeout, provision: true, piped: a.passwordStdin)
        case let a as Spook.Inspect: try json(inspect(a.name))
        case let a as Spook.Ip:
            let ip = try inspect(a.name).machine.ip
            if asJSON { try json(["ip": ip]) } else { output(ip) }
        case let a as Spook.Ssh:
            guard !noInput, !asJSON else { throw Failure("Use exec with noninteractive SSH.") }
            try connect(inspect(a.name), [], false)
        case let a as Spook.Exec:
            guard !a.command.isEmpty, a.all != (a.name != nil) else {
                throw Failure("Use spook exec NAME or --all followed by -- COMMAND.", code: 2)
            }
            if let name = a.name, a.timeout == nil, !noInput, !asJSON {
                try connect(inspect(name), a.command, false)
            } else { pending = { try await cli.executeRemote(a) } }
        case let a as Spook.Cp: pending = { try await cli.copyFiles(a) }
        case is Spook.NetworkList: try listMachines(network: true, all: true)
        case let a as Spook.Ps:
            try checkInterval(a.interval)
            if a.watch { pending = { try await cli.watch(interval: a.interval, all: a.all) } }
            else { try listMachines(network: false, all: a.all) }
        case let a as Spook.Top:
            try checkInterval(a.interval)
            pending = { try await cli.dashboard(interval: a.interval, guest: a.guest) }
        case let a as Spook.Stats:
            try checkInterval(a.interval)
            pending = { try await cli.stats(a) }
        case let a as Spook.Logs: pending = { try await cli.history(a.name, since: a.since, follow: a.follow) }
        case let a as Spook.Events: pending = { try await cli.history(nil, since: a.since, follow: !a.once) }
        case is Spook.ConfigList: try configList()
        case let a as Spook.SetOption: try configChange(a.key, value: a.value)
        case let a as Spook.Unset: try configChange(a.key, value: nil)
        default: try manageStorage(action)
        }
    }

    mutating func perform(_ arguments: [String]) async throws {
        try run(arguments)
        try await pending?()
    }
}
