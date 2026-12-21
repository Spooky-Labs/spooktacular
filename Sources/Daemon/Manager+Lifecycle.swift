import Foundation
import Virtualization

extension Manager {
    /// Reserve guest capacity and all attachments until startup fails or the VM stops.
    func start(_ request: Request, record: Machine) async throws -> Response {
        let name = record.name
        guard live[name] == nil else { throw Failure("\(name) is already active.") }
        try checkCapacity(record.guest)
        try Hardware.checkResources(record.cpus, record.memory)
        let names = request.volumes ?? []
        guard Set(names).count == names.count else { throw Failure("Repeated data volume.") }
        let disks = try names.map { try availableVolume($0) }
        let share = try request.share.map(installationDirectory)
        let vm = try makeGuest(Hardware(folder: folder(name), dataDisks: disks, share: share), record)
        // Reserve capacity and volumes together before boot can suspend.
        let session = GuestSession(runtime: vm, volumes: names)
        activate(session, for: name)
        do {
            try await session.boot(record, password: request.password, delegate: self)
            // A delegate callback can finish the VM while boot is suspended.
            guard live[name] === session else { throw Failure("\(name) stopped during startup.") }
            if record.firstBoot {
                var provisioned = record
                provisioned.firstBoot = false
                try MachineFiles.save(provisioned, to: folder(name))
                remember(provisioned)
            }
        } catch {
            releaseFailedStart(session, for: name)
            throw error
        }
        session.startedAt = Date()
        return Response(message: "Started \(name) (\(record.ip)).")
    }

    /// Pause, resume, request shutdown or power off an active guest.
    func control(_ request: Request, record: Machine) async throws -> Response {
        let name = record.name
        guard let session = live[name] else { throw Failure("\(name) is stopped.") }
        let vm = session.runtime
        if request.command == .pause {
            guard vm.canPause else { throw Failure("Cannot pause \(name) in its current state.") }
            try await vm.pause()
            return Response(message: "Paused \(name).")
        }
        if request.command == .resume {
            guard vm.canResume else { throw Failure("Cannot resume \(name) in its current state.") }
            try await vm.resume()
            return Response(message: "Resumed \(name).")
        }
        if request.force {
            guard vm.canStop else { throw Failure("Cannot power off \(name) in its current state.") }
            try await vm.stop()
            if live[name] === session { try stopped(name) }
            return Response(message: record.ephemeral == true ? "Removed \(name)." : "Stopped \(name).")
        }
        guard vm.canRequestStop else {
            if vm.state == .paused { throw Failure("Resume \(name) before requesting shutdown.") }
            throw Failure("Cannot request shutdown of \(name) in its current state.")
        }
        try vm.requestStop()
        let hint = record.guest == .macos ? " macOS may ask for confirmation in the guest." : ""
        return Response(message: "Requested shutdown of \(name)." + hint)
    }

    private func installationDirectory(_ path: String) throws -> URL {
        let url = URL(fileURLWithPath: path, isDirectory: true)
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL.path
        let attributes = try FileManager.default.attributesOfItem(atPath: path)
        guard operatorID == geteuid(), path == resolved, path != "/",
              attributes[.type] as? FileAttributeType == .typeDirectory,
              (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == operatorID,
              !([root, home] + placements.values.map(\.directory)).contains(where: {
                  let base = $0.resolvingSymlinksInPath().path
                  return path == base || path.hasPrefix(base + "/") || base.hasPrefix(path + "/")
              }) else {
            throw Failure("Share a dedicated operator-owned directory outside the library. Service and operator must match.")
        }
        return url
    }
}
