import Foundation

let serviceName = "com.spooktacular.app.daemon"
let spookVersion = "0.3.0"

func requirement(_ identifier: String) -> String {
    "anchor apple generic and certificate leaf[subject.OU] = \"4AM5US9G8B\" and identifier \"\(identifier)\""
}

struct Failure: LocalizedError, Sendable {
    let errorDescription: String?
    let code: Int32
    init(_ message: String, code: Int32 = 1) {
        errorDescription = message
        self.code = code
    }
}

@objc(SpookService) protocol SpookService {
    func perform(_ request: Data, image: FileHandle?, reply: @escaping (Data) -> Void)
}

struct Request: Codable {
    enum Command: String, Codable, CaseIterable {
        case info, create, run, ps, inspect, stop, pause, resume, rm, image, templateCreate, templateList, templateRemove, snapshotCreate, snapshotList, snapshotRestore, snapshotRemove
        case events, images, imageRemove, diskUsage, prune, progress, storage
    }
    var command: Command
    var name = ""
    var guest = Guest.macos
    var user = "developer"
    var cpus: Int?
    var memory: UInt64?
    var disk: UInt64?
    var password: String?
    var source: String?
    var account: Account?
    var ephemeral: Bool?
    var force = false
    var protocolVersion: Int? = 1
    var dryRun: Bool?
    var operation: UUID?
}

struct Response: Codable {
    var message = ""
    var machines: [Status] = []
    var error: String?
    var protocolVersion: Int? = 1
    var events: [VMEvent]?
    var files: [StorageItem]?
    var progress: JobProgress?
    var volumeFree: UInt64?
    var storagePath: String?
    var storageWritable: Bool?
    var virtualizationEntitled: Bool?
    var vmnetEntitled: Bool?
}
