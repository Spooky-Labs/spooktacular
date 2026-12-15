import Foundation
import Virtualization
import Security

@MainActor
final class Manager: NSObject, @preconcurrency VZVirtualMachineDelegate {
    private let root: URL
    private var images: URL { root.appendingPathComponent("images") }
    private var machines: URL { root.appendingPathComponent("machines") }
    private var records = [String: Machine]()
    private var live = [String: VZVirtualMachine]()
    private var busy = Set<String>()
    private var errors = [String: String]()
    private var installing: Guest?
    private var fetching = false

    init(root: URL) throws {
        self.root = root
        super.init()
        let fm = FileManager.default
        for directory in [images, machines] {
            try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        for folder in try fm.contentsOfDirectory(at: machines, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) {
            let data = try Data(contentsOf: folder.appendingPathComponent("config.json"))
            let record = try JSONDecoder().decode(Machine.self, from: data)
            guard record.name == folder.lastPathComponent, Self.validName(record.name) else {
                throw Failure("Invalid machine record in \(folder.path)")
            }
            records[record.name] = record
        }
    }

    static func validName(_ name: String) -> Bool {
        name.wholeMatch(of: #/[a-z][a-z0-9_-]{0,62}/#) != nil
    }

    private func folder(_ name: String) -> URL { machines.appendingPathComponent(name) }

    private func save(_ machine: Machine, to directory: URL) throws {
        let data = try JSONEncoder().encode(machine)
        try data.write(to: directory.appendingPathComponent("config.json"), options: .atomic)
    }

    private func status(_ machine: Machine) -> Status {
        let name = machine.name
        let state = live[name].map { vm in
            switch vm.state {
            case .running: return "running"
            case .paused: return "paused"
            case .pausing: return "pausing"
            case .resuming: return "resuming"
            case .starting: return "starting"
            case .stopping: return "stopping"
            case .stopped: return "stopped"
            case .error: return "error"
            default: return "transitioning"
            }
        } ?? "stopped"
        return Status(machine: machine, state: state, lastError: errors[name])
    }

    private func checkCapacity(_ guest: Guest) throws {
        let count = live.keys.filter { records[$0]?.guest == .macos }.count
        if guest == .macos && count + (installing == .macos ? 1 : 0) >= 2 {
            throw Failure("Two macOS guests are already active. Stop one before starting or installing another.")
        }
    }

    private func latest() async throws -> URL {
        guard !fetching else { throw Failure("An image download is already in progress.") }
        fetching = true
        defer { fetching = false }
        return try await Images.latest(in: images)
    }

    private func create(_ request: Request, image: FileHandle?) async throws -> Response {
        let name = request.name
        guard records[name] == nil, installing == nil else {
            throw Failure("Machine already exists or another installation is in progress.")
        }
        guard Self.validName(request.user) else { throw Failure("Invalid guest username.") }
        try checkCapacity(request.guest)
        installing = request.guest
        defer { installing = nil }
        let stage = machines.appendingPathComponent(".install-\(UUID().uuidString)")
        let fm = FileManager.default
        try fm.createDirectory(at: stage, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: stage) }
        let hardware = Hardware(folder: stage)
        var cpu = request.cpus ?? 4
        var memory = request.memory ?? 8 * gib
        var disk = request.disk ?? 64 * gib
        var restore: URL?
        switch request.guest {
        case .macos:
            let ipsw: URL
            if let image {
                ipsw = stage.appendingPathComponent("source.ipsw")
                try await Images.copy(image, to: ipsw)
            } else {
                ipsw = try await latest()
            }
            let metadata = try await Images.load(ipsw)
            guard metadata.operatingSystemVersion.majorVersion >= 27,
                  let requirements = metadata.mostFeaturefulSupportedConfiguration else {
                throw Failure("A compatible macOS 27 or later IPSW is required.")
            }
            let minimumCPU = requirements.minimumSupportedCPUCount
            let minimumRAM = requirements.minimumSupportedMemorySize
            if request.cpus == nil { cpu = max(cpu, minimumCPU) }
            if request.memory == nil { memory = max(memory, minimumRAM) }
            guard cpu >= minimumCPU, memory >= minimumRAM, disk > 0, disk <= UInt64(Int64.max) else {
                throw Failure("Image requires at least \(minimumCPU) CPUs and \(minimumRAM / (1 << 20)) MiB of memory. Check disk size too.")
            }
            try hardware.initializeMac(requirements.hardwareModel, size: disk)
            restore = ipsw
        case .linux:
            guard let image, request.disk == nil else {
                throw Failure("Linux needs an installed ARM64 EFI raw disk. Its size is inherited.")
            }
            try await Images.copy(image, to: hardware.disk)
            guard let size = try fm.attributesOfItem(atPath: hardware.disk.path)[.size] as? NSNumber else { throw Failure("Missing disk size.") }
            disk = size.uint64Value
            _ = try VZEFIVariableStore(creatingVariableStoreAt: hardware.variables)
        }
        let destinations = try Network.routes()
        let excluded = Set(records.values.map(\.subnet))
        var record = Machine(name: name, guest: request.guest, user: request.user, cpus: cpu,
                             memory: memory, disk: disk, mac: VZMACAddress.randomLocallyAdministered().string,
                             subnet: try Network.allocate(excluding: excluded, destinations: destinations),
                             firstBoot: request.guest == .macos)
        let vm = try Network.reserve(&record, excluding: excluded, destinations: destinations) {
            try hardware.makeVM($0)
        }
        if let restore {
            let installer = VZMacOSInstaller(virtualMachine: vm, restoringFromImageAt: restore)
            try await installer.install()
            if image != nil { try fm.removeItem(at: restore) }
        }
        try save(record, to: stage)
        try fm.moveItem(at: stage, to: folder(name))
        records[name] = record
        return Response(message: "Created \(name). Start with spook run \(name).")
    }

    func handle(_ request: Request, image: FileHandle?) async throws -> Response {
        let name = request.name
        switch request.command {
        case .info:
            let task = SecTaskCreateFromSelf(nil)
            func enabled(_ key: String) -> Bool {
                guard let task else { return false }
                return SecTaskCopyValueForEntitlement(task, key as CFString, nil) as? Bool == true
            }
            return Response(message: """
            Service          spookd \(spookVersion) online
            Virtualization   \(enabled("com.apple.security.virtualization") ? "entitled" : "missing entitlement")
            vmnet            \(enabled("com.apple.developer.networking.vmnet") ? "entitled" : "missing entitlement")
            Active machines  \(live.count)
            Storage          \(root.path)
            """)
        case .ps:
            return Response(machines: records.values.sorted { $0.name < $1.name }.map(status))
        case .image:
            return Response(message: try await latest().lastPathComponent)
        default: break
        }
        guard Self.validName(name) else { throw Failure("Use a lowercase machine name starting with a letter, up to 63 characters.") }
        if request.command == .create { return try await create(request, image: image) }
        guard var record = records[name] else { throw Failure("Unknown machine '\(name)'.") }
        if request.command == .inspect { return Response(machines: [status(record)]) }
        guard busy.insert(name).inserted else { throw Failure("\(name) is busy.") }
        defer { busy.remove(name) }
        switch request.command {
        case .run:
            guard live[name] == nil else { throw Failure("\(name) is already active.") }
            try checkCapacity(record.guest)
            let vm = try Hardware(folder: folder(name)).makeVM(record)
            vm.delegate = self
            live[name] = vm
            errors[name] = nil
            do {
                if record.firstBoot {
                    guard let password = request.password, !password.isEmpty else {
                        throw Failure("First boot requires a guest password.")
                    }
                    let setup = VZMacGuestProvisioningOptions()
                    setup.username = record.user
                    setup.fullName = record.user
                    setup.password = password
                    setup.enablesRemoteLogin = true
                    setup.logsInAutomatically = false
                    let options = VZMacOSVirtualMachineStartOptions()
                    try options.setGuestProvisioning(setup)
                    try await vm.start(options: options)
                    record.firstBoot = false
                    try save(record, to: folder(name))
                    records[name] = record
                } else {
                    try await vm.start()
                }
            } catch {
                if vm.state == .stopped || vm.state == .error { live[name] = nil }
                throw error
            }
            return Response(message: "Started \(name) (\(record.ip)). SSH may take a few minutes.")
        case .rm:
            guard live[name] == nil, request.force else { throw Failure("Stop the machine and confirm removal first.") }
            // Remove from the catalog atomically before reclaiming the disk.
            let removed = machines.appendingPathComponent(".removed-\(UUID().uuidString)")
            try FileManager.default.moveItem(at: folder(name), to: removed)
            records[name] = nil
            errors[name] = nil
            try FileManager.default.removeItem(at: removed)
            return Response(message: "Removed \(name).")
        case .pause, .resume, .stop:
            guard let vm = live[name] else { throw Failure("\(name) is stopped.") }
            if request.command == .pause {
                try await vm.pause()
                return Response(message: "Paused \(name).")
            }
            if request.command == .resume {
                try await vm.resume()
                return Response(message: "Resumed \(name).")
            }
            if request.force {
                try await vm.stop()
                live[name] = nil
                return Response(message: "Stopped \(name).")
            }
            try vm.requestStop()
            return Response(message: "Requested shutdown of \(name).")
        default: throw Failure("Unsupported command.")
        }
    }

    func guestDidStop(_ virtualMachine: VZVirtualMachine) {
        if let name = live.first(where: { $0.value === virtualMachine })?.key { live[name] = nil }
    }

    func virtualMachine(_ virtualMachine: VZVirtualMachine, didStopWithError error: Error) {
        if let name = live.first(where: { $0.value === virtualMachine })?.key {
            errors[name] = error.localizedDescription
            live[name] = nil
        }
    }
}
