import Foundation
import Virtualization

extension Manager {
    /// The CLI owns registry credentials and verifies the manifest and layer.
    /// The service accepts only a transient descriptor, never a caller-supplied path.
    private nonisolated static func checkTransferFile(_ file: FileHandle) throws {
        var info = stat()
        guard fstat(file.fileDescriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 0 else {
            throw Failure("Use an anonymous regular file to transfer a registry image.")
        }
    }

    /// The template reservation pins the immutable capture until the last byte is written.
    func exportTemplate(_ request: Request, image: FileHandle?) async throws -> Response {
        guard let image else { throw Failure("Missing template output file.") }
        let directory = templates.appendingPathComponent(request.name)
        let machine = try await StorageIO.write {
            try Self.checkTransferFile(image)
            try MachineFiles.requireEntry(directory)
            try GuestStorage.validateFiles(directory)
            let record = try MachineFiles.readRecord(directory)
            guard record.account?.offlineKeys != true else {
                throw Failure("Cannot export a template with offline SSH keys.")
            }
            guard request.force || (record.guest == .macos && record.firstBoot && record.stagedUserData == false) else {
                throw Failure("This template may contain credentials, scripts or private files. Review its contents before using --allow-prepared.")
            }
            _ = try GuestStorage.validate(record, folder: directory)
            try VMArchive.write(machine: record, directory: directory, to: image)
            return record
        }
        return Response(machines: [Status(machine: machine, state: "stopped")])
    }

    /// A request without a file probes the cache before the CLI downloads a layer.
    func importTemplate(name: String, digest: String, image: FileHandle?) async throws -> Response {
        let directory = templates.appendingPathComponent(name)
        let cached = try await StorageIO.write { () -> Machine? in
            var info = stat()
            if lstat(directory.path, &info) != 0 {
                guard errno == ENOENT else { throw Failure("Could not inspect the template cache.") }
                return nil
            }
            try GuestStorage.validateFiles(directory)
            let record = try MachineFiles.readRecord(directory)
            guard record.name == name, record.imageDigest == digest, record.template == nil,
                  record.account?.offlineKeys != true, (0..<8).contains(record.layers ?? 0) else {
                throw Failure("A different template already occupies \(name). No files were replaced.")
            }
            _ = try GuestStorage.validate(record, folder: directory)
            return record
        }
        if let cached {
            try Hardware.checkResources(cached.cpus, cached.memory)
            return Response(machines: [Status(machine: cached, state: "stopped")])
        }
        guard let image else { return Response() }
        try Task.checkCancellation()
        let stage = templates.appendingPathComponent(".import-\(UUID())")
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: stage) }
        let machine = try await StorageIO.write {
            try Self.checkTransferFile(image)
            let metadata = try VMArchive.extract(from: image, to: stage)
            if metadata.guest == .macos {
                try VZMacMachineIdentifier().dataRepresentation.write(to: Hardware(folder: stage).identifier, options: .withoutOverwriting)
            }
            // A template is never booted. Use TEST-NET-1 until each clone
            // receives its own real reservation, MAC and platform identity.
            let record = Machine(name: name, guest: metadata.guest, user: metadata.user,
                                 cpus: metadata.cpus, memory: metadata.memory, disk: metadata.disk,
                                 mac: VZMACAddress.randomLocallyAdministered().string, subnet: "192.0.2",
                                 firstBoot: metadata.firstBoot, account: metadata.account, layers: metadata.layers,
                                 instanceID: UUID(), imageDigest: digest, stagedUserData: metadata.stagedUserData)
            _ = try GuestStorage.validate(record, folder: stage)
            try MachineFiles.save(record, to: stage)
            return record
        }
        try Task.checkCancellation()
        try Hardware.checkResources(machine.cpus, machine.memory)
        try checkRegistryLibrary()
        guard renamex_np(stage.path, directory.path, UInt32(RENAME_EXCL)) == 0 else {
            throw Failure("Could not publish \(name). No existing template was replaced.")
        }
        return Response(machines: [Status(machine: machine, state: "stopped")])
    }
}
