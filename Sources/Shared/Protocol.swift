import Foundation

/// The launchd Mach service name shared by the client and daemon.
let serviceName = "com.spooktacular.app.daemon"
/// The version string reported by this build of the CLI.
let spookVersion = "0.11.1"

/// Version 2 removes online key delivery and guest probes. Reject older requests before changing a VM.
let spookProtocolVersion = 2
/// Only guarded requests use version 3 so a version 2 service cannot silently ignore the UUID.
let guardedRequestVersion = 3
/// A daemon unaware of network intent must refuse even an otherwise valid guarded clone.
let networkRequestVersion = 4
let managedNetworkVersion = 5

/// Builds the signing requirement for a trusted Spooky Labs component.
///
/// - Parameter identifier: The expected bundle identifier embedded in the calling product.
func requirement(_ identifier: String) -> String {
    "anchor apple generic and certificate leaf[subject.OU] = \"4AM5US9G8B\" and identifier \"\(identifier)\""
}

/// A user-facing failure with a process exit status.
struct Failure: LocalizedError, Sendable {
    /// The message suitable for the operator's diagnostic stream.
    let errorDescription: String?
    /// The exit status the CLI returns for this failure.
    let code: Int32
    /// Creates a diagnostic with a default exit status of 1.
    init(_ message: String, code: Int32 = 1) {
        errorDescription = message
        self.code = code
    }
}

/// The Objective-C-compatible XPC boundary between the operator and the daemon.
///
/// The CLI sends one encoded ``Request`` per call. The service checks the operator and the client's signing identity before exporting this interface.
@objc(SpookService) protocol SpookService {
    /// Delivers one operation and asynchronously returns its encoded response.
    ///
    /// - Parameters:
    ///   - request: The JSON representation of a ``Request``. Never log the payload.
    ///   - image: An open file descriptor for a supplied disk or restore image, when needed.
    ///   - reply: A callback that receives one encoded ``Response``, including operation errors.
    func perform(_ request: Data, image: FileHandle?, reply: @escaping @Sendable (Data) -> Void)
}

/// Reverse call on the authenticated create connection. Guest file contents stay in the calling CLI.
@objc(SpookUserDataWriter) protocol UserDataWriter {
    /// Write to a private, verified mount and return an error message or nil.
    func stage(_ path: String, device: Int32, user: String, reply: @escaping @Sendable (String?) -> Void)
}

/// A single versioned operation sent to the VM service.
///
/// Only fields relevant to the selected command need values. Some operations carry a password or an open file descriptor. Do not persist or print the full request.
struct Request: Codable {
    /// The operations understood by the service, including read-only queries and state changes.
    enum Command: String, Codable, CaseIterable {
        /// Query service capabilities, entitlements, and library status.
        case info
        /// Install macOS, import Linux, or clone a template.
        case create
        /// Place a new VM on a dedicated volume. Older daemons must reject this request.
        case createPlaced
        /// Stage a first-boot script before publishing. Older daemons must reject this request.
        case createUserData
        /// Require a service that records offline authorization and protects it from template capture.
        case createOfflineKeys
        /// Cancel a named, unpublished installation.
        case installCancel
        /// Register a complete guest from a mounted APFS volume.
        case storageAttach
        /// Forget a VM locally, preserving the volume.
        case storageDetach
        /// Migrate a stopped library VM and its snapshots.
        case storageMove
        /// Start a saved machine with optional first-boot credentials.
        case run
        /// Read the inventory including stopped VMs.
        case ps
        /// Fetch one machine and its runtime state.
        case networkSet
        case inspect
        /// Request guest shutdown, or cut power only with explicit force.
        case stop
        /// Suspend execution while retaining the machine's memory.
        case pause
        case suspend, discardState
        /// Continue a paused or suspended VM.
        case resume
        /// Remove a stopped machine and its snapshot history.
        case rm
        /// Cache the latest supported macOS restore image.
        case image
        /// Serialize an immutable local template to an operator-supplied file.
        case templateExport
        /// Look up or import a verified, digest-addressed VM template.
        case templateImport
        /// Capture a stopped machine as a reusable template.
        case templateCreate
        /// Read the template catalog.
        case templateList
        /// Delete a template without deleting its clones.
        case templateRemove
        /// Capture a stopped machine's disk and configuration.
        case snapshotCreate
        /// List a machine's saved snapshots.
        case snapshotList
        /// Replace a stopped machine with a saved snapshot.
        case snapshotRestore
        /// Delete one named snapshot.
        case snapshotRemove
        /// Read the bounded lifecycle journal.
        case events
        /// List cached restore images.
        case images
        /// Remove a cached image after confirmation.
        case imageRemove
        /// Measure library usage by category.
        case diskUsage
        /// Preview or remove eligible cached images.
        case prune
        /// Read a transient progress report by job identifier.
        case progress
        /// Select or preview the machine library location.
        case storage
        /// Check an existing dedicated folder from the service without writing.
        case storageCheck
        /// Read a stopped machine's verified boot chain.
        case diskInspect
        /// Allocate an independent sparse disk.
        case volumeCreate
        /// Report independent data disks.
        case volumeList
        /// Delete an unused disk after confirmation.
        case volumeRemove
    }
    /// The operation to dispatch.
    var command: Command
    /// The target machine or catalog entry, when the operation has a target.
    var name = ""
    /// The guest family for creation.
    var guest = Guest.macos
    /// The initial account's short name.
    var user = "developer"
    /// The requested virtual CPU count.
    var cpus: Int?
    /// Requested guest RAM in bytes.
    var memory: UInt64?
    /// Requested virtual disk capacity in bytes.
    var disk: UInt64?
    /// The first-boot password, held only for the provisioning request.
    ///
    /// > Warning: Keep this value out of command arguments, logs, and saved machine records.
    var password: String?
    /// A command-specific source, such as a template name or snapshot label.
    var source: String?
    /// Account preferences for a newly created macOS VM.
    var account: Account?
    var network: GuestNetwork?
    var requiredVersion: Int {
        if command == .networkSet || network?.address != nil || network?.policy != nil || network?.pooled != nil { return managedNetworkVersion }
        if network != nil { return networkRequestVersion }
        return expectedInstance == nil ? spookProtocolVersion : guardedRequestVersion
    }
    /// Whether to discard the machine on a successful stop.
    var ephemeral: Bool?
    /// Explicit confirmation for destructive operations, including immediate power-off.
    var force = false
    /// Guard a lifecycle action or template clone against a reused name.
    var expectedInstance: UUID?
    /// The wire format version. A missing value denotes version 1.
    var protocolVersion: Int? = spookProtocolVersion
    /// Whether to preview a supported storage operation without changing files.
    var dryRun: Bool?
    /// The identifier used to query a long-running job's progress.
    var operation: UUID?
    /// Named independent disks to attach exclusively for this boot.
    var volumes: [String]?
    /// A host directory explicitly offered read-only for this boot.
    var share: String?
    /// Explicit host mount for per-VM storage operations.
    var storageMount: String?
    /// Opt in to partial results. Older clients expect storage failures to throw.
    var detailedStorage: Bool?
    /// Full immutable OCI manifest identity. Registry credentials stay in the CLI.
    var imageDigest: String?

    /// Accepts one absolute mount point, never a device path or relative component.
    static func validMount(_ path: String) -> Bool {
        let url = URL(fileURLWithPath: path, isDirectory: true)
        return path.hasPrefix("/Volumes/") && url.pathComponents.count == 3 &&
            url.standardizedFileURL.path == url.path && !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
    }
}

/// The result of a daemon operation or a diagnostic describing its failure.
///
/// A successful reply acknowledges the operation. For a cooperative shutdown, the guest can remain running after the request succeeds.
struct Response: Codable {
    /// Returned by service status for clients that require matching capabilities.
    var serviceVersion: String?
    /// Human-readable output for the operator.
    var message = ""
    /// Runtime observations returned by inventory or inspection.
    var machines: [Status] = []
    /// The service's failure message, or nil on success.
    var error: String?
    /// The service's wire format version.
    var protocolVersion: Int? = spookProtocolVersion
    /// Lifecycle events returned from the journal.
    var events: [VMEvent]?
    /// Storage entries with logical and allocated sizes.
    var files: [StorageItem]?
    /// Virtual capacities and physical allocations for individual disk files.
    var disks: [DiskDetails]?
    /// The latest sample for the requested job, if still available.
    var progress: JobProgress?
    /// Free bytes on the machine library's volume.
    var volumeFree: UInt64?
    /// The active machine library directory.
    var storagePath: String?
    /// Whether the service can write to the library.
    var storageWritable: Bool?
    /// Whether the running service has Apple's virtualization entitlement.
    var virtualizationEntitled: Bool?
    /// Whether the running service has the vmnet entitlement.
    var vmnetEntitled: Bool?
    var networkModes: [String]?
    /// The operator can offer a private read-only folder to this service account.
    var canShareOperatorDirectory: Bool?
    /// Current reasons the installer cannot detach the service. Absent on older services.
    var upgradeBlockers: [String]?
    /// Read-only diagnostics for a dedicated mount.
    var storageInspection: StorageInspection?
}

/// Each observation requires the previous one to succeed. Stop before reading an unexpected volume.
struct StorageInspection: Codable, Sendable {
    let serviceUID: UInt32
    let expectedVolume: String?
    var mountedVolume: String?
    var directoryVerified = false
    var readable = false
    var failure: String?
}

extension Request.Command {
    /// Both operations mount and modify a new disk before publication.
    var stagesGuestFiles: Bool { self == .createUserData || self == .createOfflineKeys }
}
