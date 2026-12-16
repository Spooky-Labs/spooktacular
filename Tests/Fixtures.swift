import Foundation
@testable import SpookCore

func sample(_ name: String = "dev", firstBoot: Bool = false) -> Machine {
    Machine(name: name, guest: .macos, user: "builder", cpus: 2, memory: 4 * gib,
            disk: 32 * gib, mac: "02:00:00:00:00:01", subnet: "192.168.64", firstBoot: firstBoot)
}

func temporaryFile(_ text: String) throws -> URL {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try Data(text.utf8).write(to: path)
    return path
}
