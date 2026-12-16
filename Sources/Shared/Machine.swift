import Foundation

let gib: UInt64 = 1 << 30

enum Guest: String, Codable { case macos, linux }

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
    var startedAt: Date?
}
