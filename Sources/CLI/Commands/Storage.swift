import Foundation
import ArgumentParser

extension CLI {
    /// Maps image, snapshot, template, and disk usage commands to service operations.
    func manageStorage(_ action: any ParsableCommand) throws {
        var request: Request
        switch action {
        case let a as Spook.StorageAttach:
            request = Request(command: .storageAttach, name: a.name, storageMount: a.storage)
        case let a as Spook.StorageDetach:
            request = Request(command: .storageDetach, name: a.name, force: a.yes)
        case let a as Spook.StorageMove:
            request = Request(command: .storageMove, name: a.name, force: a.yes, storageMount: a.storage)
        case let a as Spook.VolumeCreate:
            request = Request(command: .volumeCreate, name: a.name, disk: try Settings.size(a.size))
            if dryRun { return try result("Would create volume \(a.name).") }
        case is Spook.VolumeList: request = Request(command: .volumeList)
        case let a as Spook.VolumeRemove: request = Request(command: .volumeRemove, name: a.name, force: a.yes)
        case let a as Spook.DiskInspect: request = Request(command: .diskInspect, name: a.name)
        case is Spook.TemplateList: request = Request(command: .templateList)
        case let a as Spook.TemplateCreate: request = Request(command: .templateCreate, name: a.from, source: a.template)
        case let a as Spook.TemplateRemove: request = Request(command: .templateRemove, name: a.template, force: a.yes)
        case let a as Spook.SnapshotList: request = Request(command: .snapshotList, name: a.name)
        case let a as Spook.SnapshotCreate: request = Request(command: .snapshotCreate, name: a.name, source: a.label)
        case let a as Spook.SnapshotRestore: request = Request(command: .snapshotRestore, name: a.name, source: a.label, force: a.yes)
        case let a as Spook.SnapshotRemove: request = Request(command: .snapshotRemove, name: a.name, source: a.label, force: a.yes)
        case is Spook.ImageList: request = Request(command: .images)
        case let a as Spook.ImageRemove: request = Request(command: .imageRemove, name: a.image, force: a.yes)
        case is Spook.Df: request = Request(command: .diskUsage)
        case let a as Spook.Prune: request = Request(command: .prune, force: a.yes, dryRun: dryRun || !a.yes)
        default: throw Failure("Specify a subcommand. See spook --help.", code: 2)
        }
        if let mount = request.storageMount { try validateMountPath(mount) }
        if [.storageAttach, .storageDetach, .storageMove].contains(request.command) {
            guard request.command == .storageAttach || request.force || dryRun else {
                throw Failure("Confirm the storage change with --yes.", code: 2)
            }
            request.dryRun = dryRun
        }
        if [.volumeRemove, .templateRemove, .snapshotRemove, .snapshotRestore, .imageRemove].contains(request.command) {
            if dryRun { return try result("Would perform \(request.command.rawValue) on \(request.name) \(request.source ?? "")") }
            guard request.force else { throw Failure("Confirm destructive operation with --yes.", code: 2) }
        } else if dryRun && [.templateCreate, .snapshotCreate].contains(request.command) {
            return try result("Would capture \(request.name) as \(request.source ?? "").")
        }
        let response = try send(request)
        if let disks = response.disks {
            if asJSON { return try json(disks) }
            let rows = disks.map { disk in
                [disk.name, disk.format, formatSize(UInt64(disk.capacity)), formatSize(disk.allocated), disk.machine ?? "-"]
            }
            table([["FILE","FORMAT","CAPACITY","ALLOCATED","VM"]] + rows)
        } else if let items = response.files {
            if asJSON { try json(response); return }
            output(response.message)
            table([["NAME","LOGICAL","ALLOCATED"]] + items.map {
                [$0.name, formatSize($0.logicalBytes), formatSize($0.allocatedBytes)]
            })
            if let free = response.volumeFree { output("Volume available  \(formatSize(free))") }
        } else if [.templateList, .snapshotList].contains(request.command) {
            if asJSON {
                try json(response.message.split(separator: "\n").map { line in
                    let parts = line.split(separator: "\t").map(String.init)
                    return Dictionary(uniqueKeysWithValues: zip(["name","os","state"], parts))
                })
            } else { output(response.message) }
        } else { try result(response.message) }
    }

    /// Tracks an installation or image pull with a job identifier and clears its progress display on exit.
    func install(_ request: Request, image: FileHandle? = nil, files: GuestFiles? = nil) throws {
        if dryRun { return try result("Would fetch the latest compatible restore image.") }
        var job = request
        let id = UUID()
        job.operation = id
        let reply: Response
        do {
            let renderer = ProgressRenderer(cli: self)
            renderer.start(id)
            defer { renderer.stop() }
            reply = try send(job, image: image, files: files)
        }
        if asJSON, job.expectedInstance != nil {
            guard let clone = reply.machines.first else { throw Failure("Missing clone identity.") }
            try json(clone)
        } else if job.command == .image && !asJSON { output(reply.message) }
        else { try result(reply.message) }
    }
}

/// Formats a byte count using binary size units for terminal output.
func formatSize(_ size: UInt64) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(clamping: size), countStyle: .binary)
}

extension CLI {
    /// Rejects ambiguous paths before opening an image or contacting the service.
    func validateMountPath(_ path: String) throws {
        guard Request.validMount(path) else { throw Failure("Specify a mount such as /Volumes/Runner.", code: 2) }
    }
}
