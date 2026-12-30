import Foundation
import Virtualization

extension Manager {
    /// Reserve guest capacity and all attachments until startup fails or the VM stops.
    func start(_ request: Request, record: Machine) async throws -> Response {
        let name = record.name
        guard live[name] == nil else { throw Failure("\(name) is already active.") }
        try Network.validate(record)
        try checkCapacity(record.guest)
        try Hardware.checkResources(record.cpus, record.memory)
        let names = request.volumes ?? []
        guard Set(names).count == names.count else { throw Failure("Repeated data volume.") }
        let disks = try names.map { try availableVolume($0) }
        let share = try request.share.map(installationDirectory)
        var group: Network.Group?
        if let groupName = record.network?.group {
            guard installing == nil else { throw Failure("Wait for installation to finish before starting a private network.") }
            let current = live.values.compactMap(\.networkGroup).first { $0.name == groupName }
            group = try current ?? Network.Group(name: groupName, members: records.values.filter { $0.network?.group == groupName })
        }
        let relay = try record.mode == .restricted ? NetworkRelay(record) : nil
        let hardware = Hardware(folder: folder(name), dataDisks: disks, share: share, networkGroup: group, relay: relay)
        let guest = try makeGuest(hardware, record)
        let vm = guest.runtime
        // Reserve capacity and volumes together before boot can suspend.
        let session = GuestSession(guest: guest, volumes: names, networkGroup: group, relay: relay)
        session.hasShare = share != nil
        activate(session, for: name)
        do {
            try await relay?.start()
            guard live[name] === session else { throw Failure("The VM stopped before startup.") }
            if let id = record.savedState {
                activity.record(name, "resume", "restoring")
                try await vm.restore(from: stateFile(id, of: record), delegate: self)
                guard live[name] === session, vm.canResume else { throw Failure("Restore did not pause the VM.") }
                // Never let a later boot replay memory against a disk that has advanced.
                do { try consumeState(id, of: record) }
                catch { try await vm.stop(); throw error }
                activity.record(name, "resume", "resuming")
                try await vm.resume()
            } else {
                try await session.boot(record, password: request.password, delegate: self)
            }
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
        return Response(message: "Started \(name) (\(record.addressLabel)).")
    }

    /// Pause, resume, request shutdown or power off an active guest.
    func control(_ request: Request, record: Machine) async throws -> Response {
        let name = record.name
        guard let session = live[name] else { throw Failure("\(name) is stopped.") }
        let vm = session.runtime
        if request.command == .suspend { return try await suspend(record, session: session) }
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

    private func suspend(_ record: Machine, session: GuestSession) async throws -> Response {
        let name = record.name, vm = session.runtime
        guard root == home, placements[name] == nil, record.guest == .macos, !record.firstBoot,
              record.ephemeral != true, session.volumes.isEmpty, !session.hasShare,
              [.shared, .none].contains(record.mode), vm.canPause else {
            throw Failure("Suspend requires a running, persistent macOS VM in the local library with shared or no networking and no extra disks or shares.")
        }
        if case let .failure(error) = session.saveSupport {
            activity.record(name, "suspend", "unsupported")
            throw Failure("Cannot suspend \(name). macOS rejected save and restore for this configuration. \(error.localizedDescription) Use spook pause to keep the VM in memory.")
        }
        let id = UUID(), file = stateFile(id, of: record)
        activity.record(name, "suspend", "pausing")
        do {
            try await vm.pause()
            guard live[name] === session, vm.state == .paused else { throw Failure("VM changed while pausing.") }
            activity.record(name, "suspend", "saving")
            try await vm.saveMachineStateTo(url: file)
            guard live[name] === session, vm.state == .paused, vm.canStop else { throw Failure("VM changed while saving.") }
            // Commit the pointer before releasing RAM. A full disk must leave a resumable VM.
            activity.record(name, "suspend", "committing")
            var saved = record
            saved.savedState = id
            try MachineFiles.save(saved, to: folder(name))
            remember(saved)
        } catch {
            try? FileManager.default.removeItem(at: file)
            if vm.state == .error { runtimeFailed(vm, error: error) }
            guard live[name] === session, vm.state != .stopped else {
                throw Failure("The VM stopped during suspend. No saved state was committed. Check spook inspect \(name) before restarting. \(error.localizedDescription)")
            }
            if vm.state == .paused, vm.canResume {
                activity.record(name, "suspend", "resuming")
                try await vm.resume()
            }
            throw error
        }
        activity.record(name, "suspend", "stopping")
        do {
            try await vm.stop()
            if live[name] === session { try stopped(name) }
        } catch {
            // If the paused VM survives a failed stop, prefer that live copy.
            if live[name] === session, vm.canResume {
                try consumeState(id, of: record)
                activity.record(name, "suspend", "resuming")
                try await vm.resume()
            }
            throw error
        }
        return Response(message: "Suspended \(name).")
    }

    private func stateFile(_ id: UUID, of record: Machine) -> URL {
        folder(record.name).appendingPathComponent(id.uuidString + ".vzvmsave")
    }

    func consumeState(_ id: UUID, of record: Machine) throws {
        var cleared = record
        cleared.savedState = nil
        try MachineFiles.save(cleared, to: folder(record.name))
        remember(cleared)
        try? FileManager.default.removeItem(at: stateFile(id, of: record))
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
