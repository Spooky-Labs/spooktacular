import Foundation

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
    // Dashboard signal handlers must not survive the handoff to OpenSSH.
    for number in [SIGINT, SIGTERM, SIGHUP] { signal(number, SIG_DFL) }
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
}
