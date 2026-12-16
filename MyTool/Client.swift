import Foundation

private final class Pending: @unchecked Sendable {
    private let lock = NSLock()
    private let done = DispatchSemaphore(value: 0)
    private var result: Result<Data, Error>?

    func finish(_ value: Result<Data, Error>) {
        lock.lock()
        defer { lock.unlock() }
        guard result == nil else { return }
        result = value
        done.signal()
    }

    func receive(until deadline: DispatchTime) throws -> Data {
        guard done.wait(timeout: deadline) == .success else {
            throw Failure("Timed out waiting for spookd. Check spook ps before retrying.")
        }
        lock.lock()
        defer { lock.unlock() }
        guard let result else { throw Failure("Missing service response.") }
        return try result.get()
    }
}

func sendRequest(_ request: Request, image: FileHandle?) throws -> Response {
    let connection = NSXPCConnection(machServiceName: serviceName, options: .privileged)
    connection.setCodeSigningRequirement(requirement("com.spooktacular.app"))
    return try exchange(request, image: image, over: connection)
}

func exchange(_ request: Request, image: FileHandle?, over connection: NSXPCConnection,
              timeout: DispatchTime? = nil) throws -> Response {
    let data = try JSONEncoder().encode(request)
    connection.remoteObjectInterface = NSXPCInterface(with: SpookService.self)
    let pending = Pending()
    let disconnected = {
        pending.finish(.failure(Failure("Cannot connect to spookd. Check service installation, signing and user access.")))
    }
    connection.invalidationHandler = disconnected
    connection.interruptionHandler = disconnected
    connection.resume()
    defer { connection.invalidate() }
    guard let proxy = connection.remoteObjectProxyWithErrorHandler({ error in
        pending.finish(.failure(Failure("Cannot contact spookd. \(error.localizedDescription)")))
    }) as? SpookService else { throw Failure("Cannot access spookd.") }
    proxy.perform(data, image: image) { pending.finish(.success($0)) }
    let slow: [Request.Command] = [.create, .image, .templateCreate, .snapshotCreate, .snapshotRestore]
    let deadline = timeout ?? (slow.contains(request.command) ? .distantFuture : .now() + 60)
    let bytes = try pending.receive(until: deadline)
    let response = try JSONDecoder().decode(Response.self, from: bytes)
    if let error = response.error { throw Failure(error) }
    return response
}

func ssh(_ status: Status, command: [String], shutdown: Bool = false) throws {
    guard status.state == "running" else { throw Failure("Start the machine first.") }
    let machine = status.machine
    // OpenSSH joins the remote arguments with spaces before invoking the shell.
    let remote = command.map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    var arguments = ["/usr/bin/ssh", "-o", "HostKeyAlias=\(machine.hostAlias)"]
    if shutdown { arguments.append("-t") }
    arguments += ["\(machine.user)@\(machine.ip)"] + remote
    var argv = arguments.map { strdup($0) }
    defer { argv.forEach { free($0) } }
    guard !argv.contains(where: { $0 == nil }) else { throw Failure("Cannot allocate SSH arguments.") }
    argv.append(nil)
    // Keep OpenSSH in the foreground process group so it can read the TTY.
    if shutdown {
        // Only this path needs the parent CLI to survive and observe VM state.
        var pid = pid_t()
        let code = posix_spawn(&pid, arguments[0], nil, nil, &argv, environ)
        guard code == 0 else { throw Failure(String(cString: strerror(code))) }
        var result: Int32 = 0
        while waitpid(pid, &result, 0) < 0 {
            if errno != EINTR { throw Failure(String(cString: strerror(errno))) }
        }
        // A shutdown can close the SSH transport (255) before a clean exit.
        // The daemon must confirm the VM actually stopped in either case.
        guard result == 0 || result == (255 << 8) else { throw Failure("Guest shutdown failed.") }
        return
    }
    execv(arguments[0], &argv)
    throw Failure("Cannot start OpenSSH: \(String(cString: strerror(errno)))")
}

func probeSSH(_ ip: String) throws -> Bool {
    let probe = Process()
    probe.executableURL = URL(fileURLWithPath: "/usr/bin/nc")
    probe.arguments = ["-z", "-G", "2", ip, "22"]
    probe.standardError = FileHandle.nullDevice
    try probe.run()
    probe.waitUntilExit()
    return probe.terminationStatus == 0
}

extension CLI {
    func inspect(_ name: String) throws -> Status {
        guard let status = try send(Request(command: .inspect, name: name)).machines.first else {
            throw Failure("No machine details returned.")
        }
        return status
    }

    func waitForSSH(_ machine: Machine, timeout: TimeInterval) throws {
        guard machine.account?.remoteLogin != false else { throw Failure("Remote Login is disabled.") }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            guard try inspect(machine.name).state == "running" else { throw Failure("Guest stopped before SSH became available.") }
            if try portReady(machine.ip) { return }
            sleep(2)
        }
        throw Failure("Guest started but SSH port 22 was not reachable within \(Int(timeout)) seconds. Retry with spook wait or spook provision.")
    }

    func shutdown(_ name: String, force: Bool, viaSSH: Bool) throws {
        if viaSSH {
            let guest = try inspect(name)
            guard guest.machine.guest == .macos else { throw Failure("--ssh shutdown requires a macOS guest.") }
            try connect(guest, ["/usr/bin/sudo", "/sbin/shutdown", "-h", "now"], true)
        } else {
            message(try send(Request(command: .stop, name: name, force: force)).message, force ? .stopped : .progress)
            if force { return }
        }
        let deadline = Date().addingTimeInterval(120)
        repeat {
            let machines = try send(Request(command: .ps)).machines
            guard let status = machines.first(where: { $0.machine.name == name }) else {
                message("Removed \(name).")
                return
            }
            if status.state == "stopped" {
                if let error = status.lastError { throw Failure(error) }
                message("Stopped \(name).", .stopped)
                return
            }
            sleep(1)
        } while Date() < deadline
        throw Failure("Shutdown timed out. No power cut attempted. Try --ssh for macOS or --force to cut power.")
    }
}
