import Foundation

struct VMEvent: Codable {
    var id = UUID()
    var date = Date()
    let machine: String
    let action: String
    let outcome: String
}

struct StorageItem: Codable {
    let name: String
    let logicalBytes: UInt64
    let allocatedBytes: UInt64
}

struct JobProgress: Codable {
    let stage: String
    var completed: Int64?
    var total: Int64?
    var bytesPerSecond: Double?
}

func validIdentifier(_ name: String) -> Bool {
    name.wholeMatch(of: #/[a-z][a-z0-9_-]{0,62}/#) != nil
}
