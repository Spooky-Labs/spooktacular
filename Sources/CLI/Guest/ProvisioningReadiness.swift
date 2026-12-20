import Foundation

/// Check one stock macOS guest without a password, a login attempt or a known_hosts update.
enum ProvisioningReadiness {
    /// Restrict OpenSSH to one canonical address. Never accept a range, option or host list.
    static func exchange(_ address: String, until deadline: DispatchTime,
                         executable: URL = URL(fileURLWithPath: "/usr/bin/ssh-keyscan")) throws -> Bool {
        var ip = in_addr()
        guard !address.utf8.contains(0), inet_pton(AF_INET, address, &ip) == 1 else {
            throw Failure("Invalid guest IPv4 address for SSH provisioning.")
        }
        guard DispatchTime.now() < deadline else { return false }
        let process = Process()
        process.executableURL = executable
        process.arguments = ["-4", "-T", "5", "-t", "ed25519", address]
        process.environment = ["LC_ALL": "C"]
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        // One Ed25519 public key is small and fixed-size. Never persist or log the response.
        let output = Pipe()
        process.standardOutput = output
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        try process.run()
        try output.fileHandleForWriting.close()
        guard finished.wait(timeout: deadline) == .success else {
            if process.isRunning { process.terminate() }
            return false
        }
        guard process.terminationReason == .exit, process.terminationStatus == 0,
              let bytes = try output.fileHandleForReading.read(upToCount: 256) else { return false }
        let fields = String(decoding: bytes, as: UTF8.self).split(whereSeparator: \.isWhitespace)
        guard fields.count == 3, fields[0] == address, fields[1] == "ssh-ed25519" else { return false }
        return ed25519PublicKey(fields[2]) != nil
    }
}

extension CLI {
    /// The server key here proves only that SSH responded. The real connection enforces its own trust policy.
    func waitForProvisioningExchange(_ machine: Machine, boot: UUID, deadline: DispatchTime) throws {
        message("macOS denied both greeting checks. Checking SSH availability with OpenSSH before provisioning.", .warning)
        let request = Request(command: .inspect, name: machine.name)
        func checkBoot() throws {
            let response = try send(request, deadline: deadline)
            try validateBoot(response, machine: machine, boot: boot)
            guard response.machines.first?.machine.account?.remoteLogin != false else {
                throw Failure("Remote Login is disabled.")
            }
        }
        while DispatchTime.now() < deadline {
            try checkBoot()
            guard DispatchTime.now() < deadline else { break }
            let ready = try provisioningExchange(machine.ip, min(deadline, .now() + 6))
            guard DispatchTime.now() < deadline else { break }
            if ready {
                try checkBoot()
                if DispatchTime.now() < deadline { return }
                break
            }
            let now = DispatchTime.now()
            if now < deadline {
                Thread.sleep(forTimeInterval: min(2, Double(deadline.uptimeNanoseconds - now.uptimeNanoseconds) / 1e9))
            }
        }
        throw Failure("\(SSHProbeIssue.bothDenied) OpenSSH could not obtain an Ed25519 response before the provisioning deadline. Check Remote Login and spook ps -a.", code: 124)
    }
}
