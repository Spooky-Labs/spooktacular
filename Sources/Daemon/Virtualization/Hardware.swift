import Foundation
import DiskImageKit
import Virtualization

/// Resolves a machine's files and builds its Virtualization configuration.
struct Hardware {
    /// The root directory of one machine.
    let folder: URL
    /// Independent ASIF disks for this boot only.
    var dataDisks: [URL] = []
    /// A single read-only installation directory for this boot.
    var share: URL?
    var networkGroup: Network.Group?
    var relay: NetworkRelay?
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
        try Disks.create(disk, size: size)
    }

    /// Constructs a VM from the guest's boot files, compute allocation, disk layers, and reserved network.
    ///
    /// - Returns: A configured VM that has not yet started.
    /// - Throws: A configuration, storage, or network error before boot.
    @MainActor func makeVM(_ machine: Machine) throws -> PreparedGuest {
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
        for url in dataDisks {
            let disk = try DiskImage(opening: .open(url: url, mode: .readWrite))
            let attachment = try VZDiskImageStorageDeviceAttachment(diskImage: disk)
            config.storageDevices.append(VZVirtioBlockDeviceConfiguration(attachment: attachment))
        }
        if let share {
            let tag = machine.guest == .macos ? VZVirtioFileSystemDeviceConfiguration.macOSGuestAutomountTag : "spook"
            let device = VZVirtioFileSystemDeviceConfiguration(tag: tag)
            device.share = VZSingleDirectoryShare(directory: VZSharedDirectory(url: share, readOnly: true))
            config.directorySharingDevices = [device]
        }
        // Validation and offline restore have no active session. Never give them unfiltered access.
        if machine.mode != .restricted || relay != nil {
            config.networkDevices = try Network.devices(for: machine, group: networkGroup, relay: relay)
        }
        try config.validate()
        let guest = PreparedGuest(VZVirtualMachine(configuration: config)) {
            try config.validateSaveRestoreSupport()
        }
        if machine.savedState != nil { try guest.saveSupport.get() }
        return guest
    }
}
