import Foundation
import DiskImageKit
import Virtualization

// A frozen VM is self-contained. APFS shares the backing extents until
// a write, so deleting a template cannot invalidate an existing child.
/// Creates independent APFS clones and composes base disks with writable overlays.
enum Disks {
    /// Clones a file or directory using shared filesystem extents.
    ///
    /// - Throws: A storage error if the source and destination cannot be cloned on the same APFS volume.
    static func clone(_ source: URL, to target: URL) throws {
        guard clonefile(source.path, target.path, 0) == 0 else {
            let detail = String(cString: strerror(errno))
            throw Failure("Cannot clone VM storage (requires a single APFS volume): \(detail)")
        }
    }

    private static func layer(_ directory: URL, _ index: Int) -> URL {
        directory.appendingPathComponent("overlay-\(index).asif")
    }

    /// Opens the base disk and appends each overlay in order.
    ///
    /// - Parameters:
    ///   - directory: The machine folder containing the base disk and numbered layers.
    ///   - count: The number of existing overlays, from zero through eight.
    ///   - frozen: Whether to open every layer read-only.
    /// - Returns: A composed disk image. Only the final overlay can be writable.
    static func stack(_ directory: URL, count: Int, frozen: Bool) throws -> DiskImage {
        guard (0...8).contains(count) else { throw Failure("Invalid disk layer count.") }
        let base = directory.appendingPathComponent("disk.img")
        var image = try DiskImage(opening: .open(url: base, mode: .readOnly))
        for index in 0..<count {
            let top = index == count - 1 && !frozen
            let next = try DiskImage(opening: .open(url: layer(directory, index), mode: top ? .readWrite : .readOnly))
            image = try image.appending(next)
        }
        return image
    }

    /// Appends a new ASIF overlay to a read-only stack.
    ///
    /// - Throws: An error if the stack already contains eight overlays or disk creation fails.
    static func branch(_ directory: URL, count: Int) throws {
        guard count < 8 else { throw Failure("Template is too deeply layered. Start from a shallower template.") }
        let image = try stack(directory, count: count, frozen: true)
        _ = try image.appending(.asifLayer(url: layer(directory, count), type: .overlay))
    }

    /// Attaches a writable base disk for an unlayered guest, or the composed stack for a clone.
    static func attachment(_ directory: URL, count: Int) throws -> VZDiskImageStorageDeviceAttachment {
        if count == 0 {
            return try VZDiskImageStorageDeviceAttachment(url: directory.appendingPathComponent("disk.img"), readOnly: false)
        }
        let image = try stack(directory, count: count, frozen: false)
        return try VZDiskImageStorageDeviceAttachment(diskImage: image)
    }
}

extension Disks {
    /// Creates a new empty ASIF without replacing an existing file.
    static func create(_ url: URL, size: UInt64) throws {
        guard size > 0, size.isMultiple(of: 512), let bytes = Int(exactly: size),
              !FileManager.default.fileExists(atPath: url.path) else { throw Failure("Invalid disk capacity or file exists.") }
        _ = try DiskImage(creating: .asif(url: url, blockCount: bytes / 512, blockSize: .bytes512))
    }

    /// Describes a disk by content so legacy RAW files remain usable.
    static func details(_ url: URL) throws -> DiskDetails {
        let disk = try DiskImage(opening: .open(url: url, mode: .readOnly))
        return DiskDetails(name: url.lastPathComponent, format: disk.format == .asif ? "asif" : "raw",
                           capacity: disk.size, allocated: try LibraryStorage.measure(url).allocatedBytes,
                           uuid: disk.layerUUID, parent: disk.parentUUID)
    }

    /// Verifies parent UUIDs by rebuilding the chain before reporting individual layers.
    static func inspect(_ directory: URL, count: Int) throws -> [DiskDetails] {
        _ = try stack(directory, count: count, frozen: true)
        return try ([directory.appendingPathComponent("disk.img")] + (0..<count).map { layer(directory, $0) }).map(details)
    }
}
