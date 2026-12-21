import Foundation
import ArgumentParser

/// Routes one command invocation to the daemon, a terminal view, or an SSH operation.
///
/// Use ``perform(_:)`` to run synchronous and deferred work together. The executable also handles terminal signals while a command is active.
struct CLI {
    /// The color policy and terminal capabilities for this invocation.
    var colors = TerminalColors()
    /// The injectable XPC exchange used for requests and optional image handles.
    var transport: ((Request, FileHandle?) throws -> Response)?
    /// Nonblocking service transport for commands that run in a cancellable task.
    var asyncTransport: (Request, ContinuousClock.Instant) async throws -> Response = sendAsyncRequest
    /// The destination for normal command output.
    var output: (String) -> Void = { Swift.print($0) }
    /// A credential reader that accepts terminal or piped input.
    var readPassword: (Bool) throws -> String = guestPassword
    /// The foreground SSH handoff used for shells, remote commands, and explicit guest shutdown.
    var connect: (Status, [String], Bool) throws -> Void = ssh
    /// The installer for validated public keys and a transient guest password.
    var authorize: (Machine, [String], String) throws -> Void = GuestShell.system.installKeys
    /// Runs a password-authorized shutdown over a verified, key-authenticated connection.
    var shutdownWithPassword: (Machine, String) throws -> Void = GuestShell.system.shutdown
    /// Replaces a prepared clone's inherited host keys using its trusted source.
    var rotateKeys: (Machine, String) throws -> Void = GuestShell.system.rotateKeys
    /// The guest account creation operation.
    var createAccount: (Machine, String, String, String) throws -> Void = GuestShell.system.addAccount
    /// The operation that streams a local setup script into a guest.
    var setupScript: (FileHandle, Machine) throws -> Void = GuestShell.system.runSetup
    /// Operator-side greeting readers used only on an explicit service privacy denial.
    var localGreeting: (String, DispatchTime) throws -> Void = probeSSH
    /// A credential-free check confined to provisioning after both native checks were denied.
    var provisioningExchange: (String, DispatchTime) throws -> Bool = { try ProvisioningReadiness.exchange($0, until: $1) }
    /// The cancellable operator-side reader for guest diagnostics.
    var localGreetingAsync: (String, ContinuousClock.Instant) async throws -> Void = probeSSHAsync
    /// An authenticated read-only SSH operation for guest diagnostics and readiness.
    var guestProbe: (Machine, String, ContinuousClock.Instant) async throws -> RemoteResult = { machine, command, deadline in
        try await Remote.ssh(machine, command: command, timeout: nil, output: .probe(deadline))
    }

    /// Sends a request and checks the reply's wire version.
    ///
    /// - Throws: The transport error or a version mismatch if the daemon and CLI are incompatible.
    func send(_ request: Request, image: FileHandle? = nil, deadline: DispatchTime? = nil, files: GuestFiles? = nil) throws -> Response {
        if verbose { diagnostics?("spook → spookd  \(request.command.rawValue)") }
        if let transport { return try checked(transport(request, image)) }
        return try checked(sendRequest(request, image: image, timeout: deadline, writer: files.map { GuestFileWriter(files: $0, noInput: noInput) }))
    }

    /// Suspends until a validated reply arrives or the local request is cancelled.
    func sendAsync(_ request: Request, deadline: ContinuousClock.Instant? = nil) async throws -> Response {
        try Task.checkCancellation()
        // Keep repeated lookups inside a readiness budget out of the command trace.
        if verbose, deadline == nil { diagnostics?("spook → spookd  \(request.command.rawValue)") }
        let response = try await asyncTransport(request, deadline ?? .now + .seconds(60))
        try Task.checkCancellation()
        return try checked(response)
    }

    private func checked(_ response: Response) throws -> Response {
        guard (response.protocolVersion ?? 1) == 1 else {
            throw Failure("Incompatible service protocol. Update the CLI and daemon together.")
        }
        return response
    }

    /// Retrieves the current status and configuration for a named VM.
    func inspect(_ name: String) throws -> Status {
        try machineStatus(send(Request(command: .inspect, name: name)))
    }

    /// Look up a guest within the caller's remaining budget, or use the normal service timeout.
    func inspectAsync(_ name: String, deadline: ContinuousClock.Instant? = nil) async throws -> Status {
        try machineStatus(await sendAsync(Request(command: .inspect, name: name), deadline: deadline))
    }

    /// Read the first status from a checked inspection while retaining the response's boot identity.
    func machineStatus(_ response: Response) throws -> Status {
        guard let status = response.machines.first else {
            throw Failure("No machine details returned.")
        }
        return status
    }


    /// An optional sink for diagnostic and progress text.
    var diagnostics: ((String) -> Void)?
    /// The per-user configuration source.
    var settings = Settings()
    /// Whether to suppress progress and success messages.
    var quiet = false
    /// Whether to report the operation name for each service call.
    var verbose = false
    /// Whether to reject commands that require interactive input.
    var noInput = false
    /// Whether to emit structured results for machine consumption.
    var asJSON = false
    /// Whether supported changes should be previewed.
    var dryRun = false
    /// The asynchronous operation scheduled by the selected command, if any.
    var pending: (() async throws -> Void)?

    /// Parses a single invocation and schedules any asynchronous work in ``pending``.
    ///
    /// - Parameter arguments: Command-line arguments without the executable name.
    /// - Throws: A usage or execution error for the selected command.
    mutating func run(_ arguments: [String]) throws {
        guard let action = try parse(arguments) else { return }
        let cli = self
        switch action {
        case let a as Spook.EnvBuild: try Environment.load(a.file).write(a.output, cli: self)
        case let a as Spook.EnvInspect: try json(Environment.load(a.file))
        case let a as Spook.EnvApply: try applyEnvironment(Environment.load(a.file), to: a.name)
        case let a as Spook.EnvRun: try launchEnvironment(a)
        case let a as Spook.EnvPush: try publishEnvironment(a)
        case let a as Spook.EnvPull: try downloadEnvironment(a)
        case is Spook.Info: try hostInfo()
        case let a as Spook.Doctor:
            let checks = try hostChecks(storage: a.storage)
            if let name = a.guest {
                pending = { try await cli.diagnoseGuest(name, hostChecks: checks) }
            } else {
                try reportChecks(checks)
            }
        case is Spook.StatusCommand:
            let report = try send(Request(command: .info))
            if asJSON { try json(report) } else { output(colors.serviceStatus(report.message)) }
        case let a as Spook.InstallCancel:
            try result(send(Request(command: .installCancel, name: a.name)).message)
        case is Spook.Pull: try install(Request(command: .image))
        case let a as Spook.Create: try create(a)
        case let a as Spook.Run:
            try startMachine(a.name, wait: a.wait, setupPath: a.setup, seconds: a.timeout, piped: a.passwordStdin, volumes: a.volume, share: a.share, firstKeys: a.keys, authenticated: a.waitAuthenticated)
        case let a as Spook.Restart:
            try startMachine(a.name, wait: a.wait, setupPath: a.setup, seconds: a.timeout,
                             restart: true, force: a.force, viaSSH: a.ssh, sudoStdin: a.passwordStdin, authenticated: a.waitAuthenticated)
        case let a as Spook.Stop:
            try controlMachine(.stop, a.name, force: a.force, viaSSH: a.ssh, sudoStdin: a.passwordStdin)
        case let a as Spook.Pause: try controlMachine(.pause, a.name)
        case let a as Spook.Resume: try controlMachine(.resume, a.name)
        case let a as Spook.Rm: try controlMachine(.rm, a.name, force: a.yes)
        case let a as Spook.Add: try addAccount(a)
        case let a as Spook.Wait:
            let timeout = try settings.timeout(a.timeout)
            if a.authenticated {
                guard a.https == nil else { throw Failure("Choose --authenticated or --https.", code: 2) }
                let deadline = ContinuousClock.now + .seconds(timeout)
                pending = {
                    try await cli.waitForLogin(a.name, deadline: deadline)
                    try cli.result("Verified batch SSH login to \(a.name).")
                }
            } else if let host = a.https {
                try GuestReadiness.validate(host)
                let deadline = ContinuousClock.now.advanced(by: .seconds(timeout))
                pending = {
                    let target = try await cli.sshTarget(a.name, deadline: deadline)
                    try await cli.waitForHTTPS(target, host: host, deadline: deadline)
                }
            } else {
                try waitForSSH(inspect(a.name).machine, timeout: timeout)
                try result("Guest SSH server responded. Login has not been verified.")
            }
        case let a as Spook.Provision: try provision(a)
        case let a as Spook.Inspect: try json(inspect(a.name))
        case let a as Spook.Ip:
            let ip = try inspect(a.name).machine.ip
            if asJSON { try json(["ip": ip]) } else { output(ip) }
        case let a as Spook.Ssh:
            guard !noInput, !asJSON else { throw Failure("Use exec with noninteractive SSH.") }
            try connect(inspect(a.name), [], false)
        case var a as Spook.Exec:
            if let script = a.shell {
                guard !script.isEmpty, a.command.isEmpty else {
                    throw Failure("Choose --shell SCRIPT or -- COMMAND [ARG ...].", code: 2)
                }
                a.command = ["/bin/sh", "-c", script]
            }
            guard !a.command.isEmpty, a.all != (a.name != nil) else {
                throw Failure("Use spook exec NAME or --all followed by -- COMMAND or --shell SCRIPT.", code: 2)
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

    /// Runs an invocation through completion, including any deferred operation.
    ///
    /// - Parameter arguments: Command-line arguments without the executable name.
    /// - Throws: A parsing error, command failure, or cancellation.
    mutating func perform(_ arguments: [String]) async throws {
        try run(arguments)
        try await pending?()
    }
}
