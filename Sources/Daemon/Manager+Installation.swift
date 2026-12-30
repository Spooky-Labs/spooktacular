import Foundation
import Virtualization

extension Manager {
    private func allocateSubnet(_ spec: GuestNetwork? = nil) throws -> String {
        if let prefix = spec?.reservation?.prefix {
            guard Network.validSubnet(prefix), !records.values.contains(where: { $0.prefixes.contains(prefix) }),
                  try !routes().contains(where: { $0.intersects(prefix) }) else {
                throw Failure("Choose a free /24 in 192.168, 172.30 or 10.231 with a third octet from 64 through 254.")
            }
            return prefix
        }
        let destinations = try routes()
        return try Network.allocate(excluding: Set(records.values.flatMap(\.prefixes)), destinations: destinations)
    }

    func changeNetwork(_ request: Request, record: Machine) throws -> Response {
        let name = record.name
        guard let spec = request.network, request.expectedInstance != nil, live[name] == nil,
              installing == nil, placements[name] == nil, record.ephemeral != true,
              record.network?.pooled == nil, spec.pooled == nil else {
            throw Failure("Choose a stopped, persistent library VM with a current instance ID and no installation in progress.")
        }
        let history = history(name)
        if FileManager.default.fileExists(atPath: history.path),
           try !FileManager.default.contentsOfDirectory(atPath: history.path).isEmpty {
            throw Failure("This VM has snapshots. Clone it to change networks without invalidating those snapshots.")
        }
        if let group = record.network?.group, live.values.contains(where: { $0.networkGroup?.name == group }) {
            throw Failure("Stop the private group before changing its membership.")
        }
        var updated = record
        if record.network == spec { return Response(message: "Network unchanged.") }
        if let prefix = record.prefix, [.shared, .restricted, .hostOnly].contains(record.mode),
           [.shared, .restricted, .hostOnly].contains(spec.mode), spec.reservation?.prefix ?? prefix == prefix {
            updated.network = spec
            updated.subnet = spec.mode == .shared ? prefix : nil
            updated.hostOnlySubnet = spec.mode == .shared ? nil : prefix
            try Network.validate(updated)
        } else {
            updated.subnet = nil
            updated.hostOnlySubnet = nil
            updated.groupAddress = nil
            updated.management = nil
            try reserveNetwork(spec, for: &updated)
        }
        try MachineFiles.save(updated, to: folder(name))
        remember(updated)
        return Response(message: "Saved \(spec.mode.rawValue) networking for \(name).")
    }

    private func reserveNetwork(_ spec: GuestNetwork?, for machine: inout Machine) throws {
        machine.network = spec
        switch machine.mode {
        case .shared:
            machine.subnet = try allocateSubnet(spec)
        case .dual:
            let first = try allocateSubnet()
            let second = try Network.allocate(excluding: Set(records.values.flatMap(\.prefixes)).union([first]), destinations: routes())
            machine.hostOnlySubnet = first
            machine.management = .init(prefix: second, mac: VZMACAddress.randomLocallyAdministered().string)
        case .hostOnly, .restricted:
            machine.hostOnlySubnet = try allocateSubnet(spec)
        case .privateLAN:
            guard let group = spec?.group else {
                throw Failure("Stop all members before adding a VM to a private network.")
            }
            let members = records.values.filter { $0.network?.group == group }
            guard members.allSatisfy({ $0.network?.pooled == spec?.pooled }) else {
                throw Failure("Choose a separate group for managed private networking.")
            }
            if let active = live.values.compactMap(\.networkGroup).first(where: { $0.name == group }) {
                try active.lease(for: &machine, excluding: Set(members.compactMap(\.groupAddress)))
                break
            }
            if !members.isEmpty { _ = try Network.Group(name: group, members: members) }
            machine.hostOnlySubnet = try members.first?.prefix ?? allocateSubnet()
            let reserved = Set(members.compactMap(\.groupAddress))
            let slots = spec?.pooled == true ? Network.Group.slots : 10...254
            guard let address = slots.first(where: { !reserved.contains($0) }) else {
                throw Failure("Private network \(group) has no free reservations.")
            }
            machine.groupAddress = address
        case .none: break
        }
        try Network.validate(machine)
    }

    /// Validate a fresh install or template clone and reserve its destination before publishing.
    func create(_ request: Request, image: FileHandle?) async throws -> Response {
        let name = request.name
        guard records[name] == nil, installing == nil else {
            throw Failure("Machine already exists or another installation is in progress.")
        }
        try request.network?.validate()
        if request.network?.mode.requiresLocalLibrary == true {
            guard request.storageMount == nil, request.command != .createPlaced else {
                throw Failure("Dual, private and restricted networks require a local library VM.")
            }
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
        var record = Machine(name: name, guest: request.guest, user: request.user, cpus: cpu,
                             memory: memory, disk: disk, mac: VZMACAddress.randomLocallyAdministered().string,
                             subnet: nil,
                             firstBoot: request.guest == .macos, account: request.account, ephemeral: request.ephemeral,
                             instanceID: UUID(), stagedUserData: request.command.stagesGuestFiles)
        Activity.current?(JobProgress(stage: "Configuring guest network"))
        try reserveNetwork(request.network, for: &record)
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
        if base.mode != .shared && request.network == nil {
            throw Failure("Choose --network explicitly when cloning this template.")
        }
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
            var child = Machine(name: request.name, guest: base.guest,
                                user: base.firstBoot && request.account != nil ? request.user : base.user,
                                cpus: request.cpus ?? base.cpus, memory: request.memory ?? base.memory, disk: base.disk,
                                mac: VZMACAddress.randomLocallyAdministered().string,
                                subnet: nil,
                                firstBoot: base.firstBoot, account: request.account ?? base.account,
                                layers: count + 1, template: source, ephemeral: request.ephemeral,
                                instanceID: UUID(), imageDigest: base.imageDigest,
                                stagedUserData: stagingFiles ? true : base.stagedUserData)
            if stagingFiles {
                do { try await prepareUserData(stage, count + 1, child.user) }
                catch let error as GuestPreparation.AttachedDisk { keepAttachedDisk = true; throw error }
                try Task.checkCancellation()
            }
            try reserveNetwork(request.network, for: &child)
            var validation = hardware
            validation.networkGroup = live.values.compactMap(\.networkGroup).first { $0.name == child.network?.group }
            _ = try makeGuest(validation, child)
            try MachineFiles.save(child, to: stage)
            try publish(child, stage: stage, mount: mount)
            let hint = child.guest == .macos && !child.firstBoot
                ? " This copy inherits credentials and SSH host keys. Rotate inherited keys before allowing access or clone an unbooted template." : ""
            return Response(message: "Created \(child.name) from \(source)." + hint,
                            machines: request.expectedInstance == nil ? [] : [Status(machine: child, state: "stopped")])
        }
    }
}
