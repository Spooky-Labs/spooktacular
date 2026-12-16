import Foundation

let serviceName = "com.spooktacular.app.daemon"
let spookVersion = "0.2.0"

func requirement(_ identifier: String) -> String {
    "anchor apple generic and certificate leaf[subject.OU] = \"4AM5US9G8B\" and identifier \"\(identifier)\""
}

struct Failure: LocalizedError, Sendable {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

@objc(SpookService) protocol SpookService {
    func perform(_ request: Data, image: FileHandle?, reply: @escaping (Data) -> Void)
}

enum Guest: String, Codable { case macos, linux }

struct Request: Codable {
    enum Command: String, Codable, CaseIterable {
        case info, create, run, ps, inspect, stop, pause, resume, rm, image, templateCreate, templateList, templateRemove, snapshotCreate, snapshotList, snapshotRestore, snapshotRemove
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
}

struct Account: Codable {
    var fullName: String?
    var remoteLogin: Bool
    var autoLogin: Bool
    var keys: [String]
}

struct Machine: Codable {
    let name: String
    let guest: Guest
    let user: String
    let cpus: Int
    let memory: UInt64
    let disk: UInt64
    let mac: String
    var subnet: String
    var ip: String { subnet + ".10" }
    var firstBoot: Bool
    var account: Account?
    var layers: Int?
    var template: String?
    var ephemeral: Bool?
    var instanceID: UUID?
    var hostAlias: String { "spook-" + (instanceID?.uuidString ?? name) }
}

struct Status: Codable {
    let machine: Machine
    let state: String
    var lastError: String?
}

struct Response: Codable {
    var message = ""
    var machines: [Status] = []
    var error: String?
}

let gib: UInt64 = 1 << 30
