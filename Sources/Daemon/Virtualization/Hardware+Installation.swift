import Foundation
import Virtualization

@MainActor
extension Hardware {
    /// Check the host limits for explicit settings and for values derived from a restore image.
    static func checkResources(_ cpus: Int?, _ memory: UInt64?) throws {
        let limits = VZVirtualMachineConfiguration.self
        if let cpus, !(limits.minimumAllowedCPUCount...limits.maximumAllowedCPUCount).contains(cpus) {
            throw Failure("Choose between \(limits.minimumAllowedCPUCount) and \(limits.maximumAllowedCPUCount) virtual CPUs.")
        }
        let mib: UInt64 = 1 << 20
        if let memory, !(limits.minimumAllowedMemorySize...limits.maximumAllowedMemorySize).contains(memory) || !memory.isMultiple(of: mib) {
            throw Failure("Choose a whole number of MiB between \(limits.minimumAllowedMemorySize / mib) and \(limits.maximumAllowedMemorySize / mib).")
        }
    }

    /// Prepare an unpublished machine directory and resolve its final CPU, memory and disk sizes.
    /// Only macOS requires a subsequent restore. The manager owns the download slot and staging cleanup.
    func prepareInstallation(_ request: Request, image: FileHandle?, latest: @MainActor () async throws -> URL) async throws
        -> (cpus: Int, memory: UInt64, disk: UInt64, restore: URL?) {
        var cpu = request.cpus ?? 4
        var memory = request.memory ?? Machine.defaultMemoryGiB * gib
        switch request.guest {
        case .macos:
            let capacity = request.disk ?? 64 * gib
            let ipsw: URL
            if let image {
                ipsw = folder.appendingPathComponent("source.ipsw")
                try await Images.copy(image, to: ipsw)
            } else {
                ipsw = try await latest()
            }
            try Task.checkCancellation()
            let metadata = try await VZMacOSRestoreImage.image(from: ipsw)
            try Task.checkCancellation()
            guard metadata.operatingSystemVersion.majorVersion >= 27,
                  let requirements = metadata.mostFeaturefulSupportedConfiguration else {
                throw Failure("A compatible macOS 27 or later IPSW is required.")
            }
            let minimumCPU = requirements.minimumSupportedCPUCount
            let minimumRAM = requirements.minimumSupportedMemorySize
            if request.cpus == nil { cpu = max(cpu, minimumCPU) }
            if request.memory == nil { memory = max(memory, minimumRAM) }
            guard cpu >= minimumCPU, memory >= minimumRAM, capacity > 0, capacity <= UInt64(Int64.max) else {
                throw Failure("Image requires at least \(minimumCPU) CPUs and \(minimumRAM / (1 << 20)) MiB of memory. Check disk size too.")
            }
            try Self.checkResources(cpu, memory)
            Activity.current?(JobProgress(stage: "Creating virtual disk"))
            try initializeMac(requirements.hardwareModel, size: capacity)
            return (cpu, memory, capacity, ipsw)
        case .linux:
            guard let image, request.disk == nil else {
                throw Failure("Linux needs an installed ARM64 EFI raw disk. Its size is inherited.")
            }
            try await Images.copy(image, to: disk)
            let attributes = try FileManager.default.attributesOfItem(atPath: disk.path)
            guard let size = attributes[.size] as? NSNumber else { throw Failure("Missing disk size.") }
            _ = try VZEFIVariableStore(creatingVariableStoreAt: variables)
            return (cpu, memory, size.uint64Value, nil)
        }
    }
}
