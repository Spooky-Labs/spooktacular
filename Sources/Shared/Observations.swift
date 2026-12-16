import Foundation

/// A lifecycle event with a stable identity for polling and deduplication.
struct VMEvent: Codable {
    /// A unique identifier retained across journal reads.
    var id = UUID()
    /// The host time when the service recorded the event.
    var date = Date()
    /// The machine name, or an empty string for a host event.
    let machine: String
    /// The operation or runtime event category.
    let action: String
    /// The observed result. A submitted stop can precede a separate stopped event.
    let outcome: String
}

/// A storage report for one file or category of VM data.
struct StorageItem: Codable {
    /// The file or category label.
    let name: String
    /// The apparent size in bytes, including sparse regions.
    let logicalBytes: UInt64
    /// The filesystem allocation in bytes, which can include blocks shared by APFS clones.
    let allocatedBytes: UInt64
}

/// A transient observation of a download or installation.
struct JobProgress: Codable {
    /// A short description of the current phase.
    let stage: String
    /// Units completed so far, when reported.
    var completed: Int64?
    /// Total units expected for this phase, when known.
    var total: Int64?
    /// The estimated transfer rate for a download.
    var bytesPerSecond: Double?
}

/// Checks for a lowercase ASCII letter followed by up to 62 lowercase letters, digits, underscores, or hyphens.
func validIdentifier(_ name: String) -> Bool {
    name.wholeMatch(of: #/[a-z][a-z0-9_-]{0,62}/#) != nil
}
