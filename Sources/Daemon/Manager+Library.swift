import Foundation

extension Manager {
    /// Measure storage or manage cached restore images.
    func storageReport(_ request: Request) async throws -> Response {
        if request.command == .diskUsage {
            var items = try [machines, templates, snapshots, images, volumes].map {
                try LibraryStorage.measure(URL(fileURLWithPath: $0.path, isDirectory: true))
            }
            for (name, entry) in placements.sorted(by: { $0.key < $1.key }) {
                let measured = try? await StorageIO.read { [reader] in
                    _ = try reader.current(entry)
                    return try LibraryStorage.measure(entry.directory)
                }
                guard let item = measured else { continue }
                items.append(StorageItem(name: "storage/\(name)", logicalBytes: item.logicalBytes, allocatedBytes: item.allocatedBytes))
            }
            let note = placements.isEmpty ? "" : " Only accessible dedicated volumes are listed. Free space refers to the host library."
            return Response(message: "Shared APFS blocks can be counted more than once. Allocated size is not reclaimable space." + note,
                            files: items, volumeFree: try LibraryStorage.available(root))
        }
        let cached = try LibraryStorage.images(images)
        if request.command == .images {
            return Response(message: "Cached restore images", files: try cached.map(LibraryStorage.measure))
        }
        guard installing == nil, !fetching else { throw Failure("An image is in use. Retry after installation or download.") }
        if request.command == .imageRemove {
            guard request.force, let target = cached.first(where: { $0.lastPathComponent == request.name }) else {
                throw Failure("Select a cached image from spook image list and confirm with --yes.")
            }
            try FileManager.default.removeItem(at: target)
            return Response(message: "Removed \(request.name).")
        }
        let candidates = cached.dropFirst()
        let items = try candidates.map(LibraryStorage.measure)
        let apply = request.force && request.dryRun != true
        if apply { for file in candidates { try FileManager.default.removeItem(at: file) } }
        return Response(message: apply ? "Removed older cached images." : "Preview only. Keep the highest build and remove older IPSWs with --yes.",
                        files: items)
    }

    /// Validate an empty library and switch only after rechecking any suspended work.
    func selectLibrary(_ request: Request) async throws -> Response {
        try checkEmptyLibrary()
        let fm = FileManager.default
        var selected: LibraryLocation?
        if let path = request.source {
            guard path.hasPrefix("/Volumes/"), !path.contains(".."), !path.contains("\n") else {
                throw Failure("Use an existing empty, private APFS folder under /Volumes/.")
            }
            selected = try await StorageIO.read {
                let candidate = try LibraryLocation.validated(URL(fileURLWithPath: path, isDirectory: true))
                guard try FileManager.default.contentsOfDirectory(atPath: path).isEmpty else {
                    throw Failure("Use an empty directory owned by the service account with mode 700.")
                }
                return candidate
            }
            try checkPlacement()
            try checkEmptyLibrary()
        }
        let target = selected?.url ?? home
        if request.dryRun == true { return Response(message: "Would use \(target.path).") }
        for name in ["images","machines","templates","snapshots","volumes"] {
            try fm.createDirectory(at: target.appendingPathComponent(name), withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
        }
        try commitLibrary(selected)
        return Response(message: "Storage set to \(target.path).")
    }

    private func holder(_ name: String) -> String? {
        live.first { $0.value.volumes.contains(name) }?.key
    }

    /// Resolve a named, unused regular disk image.
    func availableVolume(_ name: String) throws -> URL {
        guard validIdentifier(name) else { throw Failure("Invalid volume name.") }
        if let owner = holder(name) { throw Failure("Volume is attached to \(owner).") }
        let url = volumes.appendingPathComponent(name + ".asif")
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true else { throw Failure("Invalid data volume.") }
        return url
    }

    /// List, create or remove independent ASIF data disks.
    func volume(_ request: Request) throws -> Response {
        let fm = FileManager.default
        if request.command == .volumeList {
            let files = try fm.contentsOfDirectory(at: volumes, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            let rows = try files.filter { $0.pathExtension == "asif" }.sorted { $0.path < $1.path }.map { url in
                var row = try Disks.details(url)
                row.machine = holder(url.deletingPathExtension().lastPathComponent)
                return row
            }
            return Response(disks: rows)
        }
        let name = request.name
        guard validIdentifier(name) else { throw Failure("Invalid volume name.") }
        if request.command == .volumeRemove {
            guard request.force else { throw Failure("Confirm removal with --yes.") }
            try MachineFiles.discard(availableVolume(name))
            return Response(message: "Removed volume \(name).")
        }
        guard let bytes = request.disk, bytes >= gib, bytes.isMultiple(of: gib) else {
            throw Failure("Supply a volume size in whole GiB.")
        }
        let stage = volumes.appendingPathComponent(".new-\(UUID()).asif")
        defer { try? fm.removeItem(at: stage) }
        try Disks.create(stage, size: bytes)
        try fm.moveItem(at: stage, to: volumes.appendingPathComponent(name + ".asif"))
        return Response(message: "Created unformatted volume \(name).")
    }
}
