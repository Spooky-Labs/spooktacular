import Foundation
import Virtualization

extension Manager {
    private func allocateSubnet() throws -> String {
        let destinations = try routes()
        return try Network.allocate(excluding: Set(records.values.map(\.subnet)), destinations: destinations)
    }

    /// Validate a fresh install or template clone and reserve its destination before publishing.
    func create(_ request: Request, image: FileHandle?) async throws -> Response {
        let name = request.name
        guard records[name] == nil, installing == nil else {
            throw Failure("Machine already exists or another installation is in progress.")
        }
        guard validIdentifier(request.user) else { throw Failure("Invalid guest username.") }
        if request.command == .createOfflineKeys || request.account?.offlineKeys == true {
            guard request.command == .createOfflineKeys, let account = request.account,
                  account.offlineKeys == true, account.remoteLogin else {
                throw Failure("Offline keys require pre-boot staging with Remote Login.")
            }
        }
        if let account = request.account {
            guard request.guest == .macos,
                  account.fullName.map({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.contains("\0") }) ?? true
            else { throw Failure("Check macOS account options.") }
        }
        try Hardware.checkResources(request.cpus, request.memory)
        let mount: LibraryLocation?
        let parent: URL
        if request.command.stagesGuestFiles && request.guest != .macos {
            throw Failure("Guest file staging requires macOS.")
        }
        if request.command == .createPlaced || (request.command.stagesGuestFiles && request.storageMount != nil) {
            guard request.ephemeral != true else { throw Failure("Dedicated storage requires a persistent VM.") }
            let target = try await destination(request)
            parent = try await prepare(target, preview: false)
            mount = target
        } else {
            mount = nil
            parent = machines
        }
        // Destination preparation suspended the actor. Recheck the global slot before claiming it.
        guard installing == nil else { throw Failure("Another installation is in progress.") }
        if let source = request.source { return try await instantiate(request, source: source, image: image, parent: parent, mount: mount) }
        try checkCapacity(request.guest)
        var paths = [parent]
        if request.guest == .macos && image == nil {
            paths += [images, FileManager.default.temporaryDirectory]
        }
        let job = InstallJob(paths: paths, available: checkSpace)
        return try await withInstallation(request.guest, name: name, job: job) {
            try await job.run {
                try await self.install(request, image: image, parent: parent, mount: mount)
            }
        }
    }

    private func install(_ request: Request, image: FileHandle?, parent: URL, mount: LibraryLocation?) async throws -> Response {
        let name = request.name
        Activity.current?(JobProgress(stage: "Preparing VM storage"))
        let stage = parent.appendingPathComponent(".install-\(UUID().uuidString)")
        let fm = FileManager.default
        try fm.createDirectory(at: stage, withIntermediateDirectories: false)
        var keepAttachedDisk = false
        defer { if !keepAttachedDisk { try? fm.removeItem(at: stage) } }
        let hardware = Hardware(folder: stage)
        let (cpu, memory, disk, restore) = try await hardware.prepareInstallation(request, image: image, latest: latest)
        let record = Machine(name: name, guest: request.guest, user: request.user, cpus: cpu,
                             memory: memory, disk: disk, mac: VZMACAddress.randomLocallyAdministered().string,
                             subnet: try allocateSubnet(),
                             firstBoot: request.guest == .macos, account: request.account, ephemeral: request.ephemeral,
                             instanceID: UUID(), stagedUserData: request.command.stagesGuestFiles)
        Activity.current?(JobProgress(stage: "Reserving private network"))
        do {
            let vm = try makeGuest(hardware, record)
            if let restore {
                Activity.current?(JobProgress(stage: "Installing macOS"))
                try await vm.install(from: restore)
                if image != nil { try fm.removeItem(at: restore) }
            }
        }
        if request.command.stagesGuestFiles {
            do { try await prepareUserData(stage, 0, record.user) }
            catch let error as GuestPreparation.AttachedDisk { keepAttachedDisk = true; throw error }
        }
        // Publication is synchronous on the VM actor after this final cancellation point.
        try Task.checkCancellation()
        try MachineFiles.save(record, to: stage)
        try publish(record, stage: stage, mount: mount)
        return Response(message: "Created \(name). Start with spook run \(name).")
    }

    private func instantiate(_ request: Request, source: String, image: FileHandle?, parent: URL, mount: LibraryLocation?) async throws -> Response {
        guard validIdentifier(source), image == nil, request.disk == nil || request.expectedInstance != nil else {
            throw Failure("Use a valid template name without an image or disk size.")
        }
        let template = templates.appendingPathComponent(source)
        try MachineFiles.requireEntry(template)
        let base = try MachineFiles.readRecord(template)
        if let expected = request.expectedInstance, base.instanceID != expected {
            throw Failure("Template source instance changed. Check the original VM UUID.")
        }
        // For a pinned remote clone, disk is an exact capacity assertion, never a resize.
        if let disk = request.disk, disk != base.disk || request.guest != base.guest {
            throw Failure("The approved template has a different operating system or disk capacity.")
        }
        let stagingFiles = request.command.stagesGuestFiles
        if stagingFiles && (base.guest != .macos || !base.firstBoot) {
            throw Failure("Guest file staging requires a macOS template captured before its first boot.")
        }
        guard base.firstBoot || request.account == nil else {
            throw Failure("A provisioned template inherits its existing account.")
        }
        if mount != nil || stagingFiles {
            return try await withInstallation(base.guest, name: request.name) {
                try await clone()
            }
        }
        return try await clone()

        func clone() async throws -> Response {
            let stage = parent.appendingPathComponent(".branch-\(UUID())")
            var keepAttachedDisk = false
            defer { if !keepAttachedDisk { try? FileManager.default.removeItem(at: stage) } }
            if mount != nil {
                try await GuestStorage.copy(template, to: stage)
                try GuestStorage.validateFiles(stage)
            } else {
                try Disks.clone(template, to: stage)
            }
            let count = base.layers ?? 0
            try Disks.branch(stage, count: count)
            let hardware = Hardware(folder: stage)
            if base.guest == .macos {
                try VZMacMachineIdentifier().dataRepresentation.write(to: hardware.identifier, options: .atomic)
            }
            let child = Machine(name: request.name, guest: base.guest,
                                user: base.firstBoot && request.account != nil ? request.user : base.user,
                                cpus: request.cpus ?? base.cpus, memory: request.memory ?? base.memory, disk: base.disk,
                                mac: VZMACAddress.randomLocallyAdministered().string,
                                subnet: try allocateSubnet(),
                                firstBoot: base.firstBoot, account: request.account ?? base.account,
                                layers: count + 1, template: source, ephemeral: request.ephemeral,
                                instanceID: UUID(), imageDigest: base.imageDigest,
                                stagedUserData: stagingFiles ? true : base.stagedUserData)
            if stagingFiles {
                do { try await prepareUserData(stage, count + 1, child.user) }
                catch let error as GuestPreparation.AttachedDisk { keepAttachedDisk = true; throw error }
                try Task.checkCancellation()
            }
            _ = try makeGuest(hardware, child)
            try MachineFiles.save(child, to: stage)
            try publish(child, stage: stage, mount: mount)
            let hint = child.guest == .macos && !child.firstBoot
                ? " This copy inherits credentials and SSH host keys. Rotate inherited keys before allowing access or clone an unbooted template." : ""
            return Response(message: "Created \(child.name) from \(source)." + hint,
                            machines: request.expectedInstance == nil ? [] : [Status(machine: child, state: "stopped")])
        }
    }
}
