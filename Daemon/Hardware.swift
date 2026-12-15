import Foundation
import Virtualization

struct Hardware {
    let folder: URL
    var disk: URL { folder.appendingPathComponent("disk.img") }
    var auxiliary: URL { folder.appendingPathComponent("auxiliary.img") }
    var model: URL { folder.appendingPathComponent("hardware-model") }
    var identifier: URL { folder.appendingPathComponent("machine-identifier") }
    var variables: URL { folder.appendingPathComponent("efi-vars") }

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
        let storage = try VZDiskImageStorageDeviceAttachment(url: disk, readOnly: false)
        config.storageDevices = [VZVirtioBlockDeviceConfiguration(attachment: storage)]
        config.networkDevices = [try Network.device(for: machine)]
        try config.validate()
        return VZVirtualMachine(configuration: config)
    }
}

enum Images {
    static func latest(in directory: URL) async throws -> URL {
        let image = try await VZMacOSRestoreImage.latestSupported
        guard image.operatingSystemVersion.majorVersion >= 27 else {
            throw Failure("The latest compatible macOS image does not support automatic setup.")
        }
        let destination = directory.appendingPathComponent("macOS-\(image.buildVersion).ipsw")
        if !FileManager.default.fileExists(atPath: destination.path) {
            let (temporary, response) = try await URLSession.shared.download(from: image.url)
            defer { try? FileManager.default.removeItem(at: temporary) }
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw Failure("Apple restore image download failed.")
            }
            // Virtualization checks the file extension before reading the image.
            let staged = directory.appendingPathComponent(".download-\(UUID().uuidString).ipsw")
            try FileManager.default.moveItem(at: temporary, to: staged)
            defer { try? FileManager.default.removeItem(at: staged) }
            let downloaded = try await load(staged)
            guard downloaded.buildVersion == image.buildVersion else {
                throw Failure("The downloaded restore image does not match Apple's catalog.")
            }
            try FileManager.default.moveItem(at: staged, to: destination)
        }
        // The restore service requires the physical URL even for a valid cache link.
        return destination.resolvingSymlinksInPath()
    }

    // Only read a descriptor opened by the client, never a client-supplied host path.
    static func copy(_ source: FileHandle, to destination: URL) async throws {
        try await Task.detached {
            var metadata = stat()
            guard fstat(source.fileDescriptor, &metadata) == 0,
                  metadata.st_mode & S_IFMT == S_IFREG, metadata.st_size > 0 else {
                throw Failure("Supply a nonempty regular image file.")
            }
            guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
                throw Failure("Cannot stage the image.")
            }
            let output = try FileHandle(forWritingTo: destination)
            defer { try? output.close() }
            guard fcopyfile(source.fileDescriptor, output.fileDescriptor, nil, copyfile_flags_t(COPYFILE_DATA)) == 0 else {
                throw Failure("Image copy failed. Check available storage.")
            }
        }.value
    }
}

extension Images {
    static func load(_ url: URL) async throws -> VZMacOSRestoreImage {
        try await withCheckedThrowingContinuation { continuation in
            VZMacOSRestoreImage.load(from: url) { continuation.resume(with: $0) }
        }
    }
}
