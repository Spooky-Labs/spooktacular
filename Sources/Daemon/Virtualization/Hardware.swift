import Foundation
import Virtualization

/// Resolves a machine's files and builds its Virtualization configuration.
struct Hardware {
    /// The root directory of one machine.
    let folder: URL
    /// The base disk image.
    var disk: URL { folder.appendingPathComponent("disk.img") }
    /// The macOS auxiliary storage file.
    var auxiliary: URL { folder.appendingPathComponent("auxiliary.img") }
    /// The serialized Mac hardware model.
    var model: URL { folder.appendingPathComponent("hardware-model") }
    /// The serialized virtual Mac identity.
    var identifier: URL { folder.appendingPathComponent("machine-identifier") }
    /// The EFI variable store for Linux.
    var variables: URL { folder.appendingPathComponent("efi-vars") }

    /// Writes a fresh Mac identity, auxiliary storage, and a base disk of the requested byte size.
    func initializeMac(_ hardware: VZMacHardwareModel, size: UInt64) throws {
        try hardware.dataRepresentation.write(to: model)
        try VZMacMachineIdentifier().dataRepresentation.write(to: identifier)
        _ = try VZMacAuxiliaryStorage(creatingStorageAt: auxiliary, hardwareModel: hardware, options: [])
        guard FileManager.default.createFile(atPath: disk.path, contents: nil) else {
            throw Failure("Could not create the guest disk.")
        }
        let handle = try FileHandle(forWritingTo: disk)
        defer { try? handle.close() }
        try handle.truncate(atOffset: size)
    }

    /// Constructs a VM from the guest's boot files, compute allocation, disk layers, and reserved network.
    ///
    /// - Returns: A configured VM that has not yet started.
    /// - Throws: A configuration, storage, or network error before boot.
    func makeVM(_ machine: Machine) throws -> VZVirtualMachine {
        let config = VZVirtualMachineConfiguration()
        config.cpuCount = machine.cpus
        config.memorySize = machine.memory
        switch machine.guest {
        case .macos:
            let platform = VZMacPlatformConfiguration()
            guard let hardware = VZMacHardwareModel(dataRepresentation: try Data(contentsOf: model)),
                  hardware.isSupported,
                  let identity = VZMacMachineIdentifier(dataRepresentation: try Data(contentsOf: identifier)),
                  FileManager.default.fileExists(atPath: auxiliary.path) else {
                throw Failure("Unsupported Mac hardware or missing platform storage.")
            }
            platform.hardwareModel = hardware
            platform.machineIdentifier = identity
            platform.auxiliaryStorage = VZMacAuxiliaryStorage(contentsOf: auxiliary)
            config.platform = platform
            config.bootLoader = VZMacOSBootLoader()
            let graphics = VZMacGraphicsDeviceConfiguration()
            graphics.displays = [VZMacGraphicsDisplayConfiguration(widthInPixels: 1920, heightInPixels: 1080, pixelsPerInch: 80)]
            config.graphicsDevices = [graphics]
            config.pointingDevices = [VZUSBScreenCoordinatePointingDeviceConfiguration()]
            config.keyboards = [VZUSBKeyboardConfiguration()]
        case .linux:
            let loader = VZEFIBootLoader()
            loader.variableStore = VZEFIVariableStore(url: variables)
            config.bootLoader = loader
            config.entropyDevices = [VZVirtioEntropyDeviceConfiguration()]
            config.memoryBalloonDevices = [VZVirtioTraditionalMemoryBalloonDeviceConfiguration()]
        }
        let storage = try Disks.attachment(folder, count: machine.layers ?? 0)
        config.storageDevices = [VZVirtioBlockDeviceConfiguration(attachment: storage)]
        config.networkDevices = [try Network.device(for: machine)]
        try config.validate()
        return VZVirtualMachine(configuration: config)
    }
}
