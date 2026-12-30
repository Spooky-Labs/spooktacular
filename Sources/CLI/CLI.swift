import Foundation
import ArgumentParser

/// Routes one command invocation to the daemon or a local operation.
///
/// Use ``perform(_:)`` to run synchronous and deferred work together. The executable also handles terminal signals while a command is active.
struct CLI {
    /// The color policy and terminal capabilities for this invocation.
    var colors = TerminalColors()
    /// Export the one-shot writer locally on the create connection. Its payload stays out of the request.
    var transport: (Request, FileHandle?, GuestFileWriter?) throws -> Response = {
        try sendRequest($0, image: $1, writer: $2)
    }
    /// Nonblocking service transport for commands that run in a cancellable task.
    var asyncTransport: (Request, ContinuousClock.Instant) async throws -> Response = sendAsyncRequest
    /// The destination for normal command output.
    var output: (String) -> Void = { Swift.print($0) }
    /// A credential reader that accepts terminal or piped input.
    var readPassword: (Bool) throws -> String = guestPassword
    /// Sends a request and checks the reply's wire version.
    ///
    /// - Throws: The transport error or a version mismatch if the daemon and CLI are incompatible.
    func send(_ request: Request, image: FileHandle? = nil, files: GuestFiles? = nil) throws -> Response {
        if verbose { diagnostics?("spook → spookd  \(request.command.rawValue)") }
        let writer = files.map { GuestFileWriter(files: $0, noInput: noInput) }
        return try transport(request.wireRequest, image, writer).checked()
    }

    /// Suspends until a validated reply arrives or the local request is cancelled.
    func sendAsync(_ request: Request) async throws -> Response {
        try Task.checkCancellation()
        if verbose { diagnostics?("spook → spookd  \(request.command.rawValue)") }
        let response = try await asyncTransport(request.wireRequest, .now + .seconds(60))
        try Task.checkCancellation()
        return try response.checked()
    }

    /// Retrieves the current status and configuration for a named VM.
    func inspect(_ name: String) throws -> Status {
        let response = try send(Request(command: .inspect, name: name))
        guard let status = response.machines.first else {
            throw Failure("No machine details returned.")
        }
        return status
    }


    /// An optional sink for diagnostic and progress text.
    var diagnostics: ((String) -> Void)?
    /// The per-user configuration source.
    var settings = Settings()
    /// Only registry transfers require ORAS. A locally cached digest also works offline.
    var registryTransport: () throws -> any OCITransport = { try ORASTransport() }
    var layerCache: () throws -> OCILayerCache? = { try OCILayerCache.configured() }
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
        case let a as Spook.ConnectRun: try connect(a)
        case let a as Spook.ConnectInstall: try configureConnection(a.endpoint)
        case let a as Spook.ConnectStatus: try connectionStatus(a)
        case is Spook.ConnectUninstall: try configureConnection(nil)
        case is Spook.Info: try hostInfo()
        case let a as Spook.Doctor:
            try reportChecks(hostChecks(storage: a.storage, upgrade: a.upgrade))
        case is Spook.StatusCommand:
            let report = try send(Request(command: .info))
            if asJSON { try json(report) } else { output(colors.serviceStatus(report.message)) }
        case let a as Spook.InstallCancel:
            try result(send(Request(command: .installCancel, name: a.name)).message)
        case let a as Spook.Pull:
            if let reference = a.reference { pending = { try await cli.pullImage(reference) } }
            else { try install(Request(command: .image)) }
        case let a as Spook.Push: pending = { try await cli.pushImage(a) }
        case let a as Spook.ImageInspect: pending = { try await cli.inspectImage(a.reference) }
        case is Spook.ImageCache: try reportCache()
        case let a as Spook.ImagePrune: try reportCache(prune: a)
        case let a as Spook.Create: try create(a)
        case let a as Spook.Run:
            try startMachine(a.name, piped: a.passwordStdin, volumes: a.volume, share: a.share, expected: a.ifInstance)
        case let a as Spook.Restart:
            try startMachine(a.name, restart: true, force: a.force)
        case let a as Spook.Stop: try controlMachine(.stop, a.name, force: a.force, expected: a.ifInstance)
        case let a as Spook.Pause: try controlMachine(.pause, a.name)
        case let a as Spook.Suspend: try controlMachine(a.discard ? .discardState : .suspend, a.name)
        case let a as Spook.Resume: try controlMachine(.resume, a.name)
        case let a as Spook.Rm: try controlMachine(.rm, a.name, force: a.yes, expected: a.ifInstance)
        case let a as Spook.Inspect: try json(inspect(a.name))
        case let a as Spook.Ip:
            let machine = try inspect(a.name).machine
            guard let ip = machine.ip else {
                throw Failure("\(machine.name) has no network adapter.", code: 3)
            }
            if asJSON { try json(["ip": ip]) } else { output(ip) }
        case let a as Spook.NetworkSet:
            guard let mode = GuestNetwork.Mode(rawValue: a.network) else { throw Failure("Unknown network mode.", code: 2) }
            let policy = try a.networkPolicy.map { try NetworkPolicy.load(URL(fileURLWithPath: $0)) }
            let spec = GuestNetwork(mode: mode, group: a.networkGroup, policy: policy, address: a.networkAddress)
            try spec.validate()
            let machine = try inspect(a.name).machine
            var request = Request(command: .networkSet, name: a.name, expectedInstance: machine.instanceID)
            request.network = spec
            let reply = try send(request)
            if asJSON { try json(reply) } else { output(reply.message) }
        case is Spook.NetworkList: try listMachines(network: true, all: true)
        case let a as Spook.Ps:
            try checkInterval(a.interval)
            if a.watch { pending = { try await cli.watch(interval: a.interval, all: a.all) } }
            else { try listMachines(network: false, all: a.all) }
        case let a as Spook.Top:
            try checkInterval(a.interval)
            pending = { try await cli.dashboard(interval: a.interval) }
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
