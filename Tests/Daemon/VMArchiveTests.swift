import Foundation
import Testing
@testable import SpookCore

@Suite("Portable VM archive", .tags(.storage))
struct VMArchiveTests {
    private let fm = FileManager.default

    private func fixture(_ body: (URL, FileHandle, URL) throws -> Void) throws {
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let source = root.appendingPathComponent("source")
        let stage = root.appendingPathComponent("stage")
        let path = root.appendingPathComponent("archive")
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: source, withIntermediateDirectories: true)
        try fm.createDirectory(at: stage, withIntermediateDirectories: false)
        for name in ["hardware-model", "auxiliary.img", "disk.img"] {
            try Data(name.utf8).write(to: source.appendingPathComponent(name))
        }
        try Data().write(to: path)
        let file = try FileHandle(forUpdating: path)
        defer { try? file.close() }
        try fm.removeItem(at: path)
        try body(source, file, stage)
    }

    @Test func deterministicMacArchiveOmitsIdentityAndUnrelatedFiles() throws {
        try fixture { source, file, stage in
            var machine = sample("personal-mac", firstBoot: true)
            machine.layers = 2
            machine.stagedUserData = true
            machine.account = Account(fullName: "Build User", remoteLogin: false, autoLogin: true)
            for name in ["overlay-0.asif", "overlay-1.asif", "machine-identifier", "config.json", "debug.log"] {
                try Data(name.utf8).write(to: source.appendingPathComponent(name))
            }
            try VMArchive.write(machine: machine, directory: source, to: file)
            let archive = try #require(try file.readToEnd())
            #expect(archive.starts(with: Data("SPOOKVM1".utf8)))
            for excluded in [machine.name, machine.mac, try #require(machine.subnet), "machine-identifier", "config.json", "debug.log"] {
                #expect(archive.range(of: Data(excluded.utf8)) == nil)
            }
            machine.instanceID = UUID()
            try file.truncate(atOffset: 0)
            try VMArchive.write(machine: machine, directory: source, to: file)
            #expect(try file.readToEnd() == archive)
            let metadata = try VMArchive.extract(from: file, to: stage)
            #expect(metadata.firstBoot && metadata.stagedUserData == true)
            #expect(metadata.account?.fullName == "Build User")
            #expect(metadata.account?.remoteLogin == false)
            #expect(metadata.layers == 2)
            let names = ["hardware-model", "auxiliary.img", "disk.img", "overlay-0.asif", "overlay-1.asif"]
            #expect(try fm.contentsOfDirectory(atPath: stage.path).sorted() == names.sorted())
            for name in names {
                #expect(try Data(contentsOf: stage.appendingPathComponent(name)) == Data(name.utf8))
            }
        }
    }

    @Test func linuxPreservesDiskHolesAndTrailingZeros() throws {
        try fixture { source, file, stage in
            let machine = Machine(name: "base", guest: .linux, user: "ci", cpus: 2, memory: gib,
                                  disk: 16 << 20, mac: "02:00:00:00:00:02", subnet: "192.168.64", firstBoot: false)
            try Data("EFI".utf8).write(to: source.appendingPathComponent("efi-vars"))
            let disk = source.appendingPathComponent("disk.img")
            let sparse = try FileHandle(forWritingTo: disk)
            try sparse.seek(toOffset: 8 << 20)
            try sparse.write(contentsOf: Data("guest".utf8))
            try sparse.truncate(atOffset: machine.disk)
            try sparse.close()
            try VMArchive.write(machine: machine, directory: source, to: file)
            let metadata = try VMArchive.extract(from: file, to: stage)
            #expect(metadata.guest == .linux)
            #expect(try fm.contentsOfDirectory(atPath: stage.path).sorted() == ["disk.img", "efi-vars"])
            let result = stage.appendingPathComponent("disk.img")
            #expect(fm.contentsEqual(atPath: disk.path, andPath: result.path))
            var original = stat(), recovered = stat()
            try #require(stat(disk.path, &original) == 0)
            try #require(stat(result.path, &recovered) == 0)
            #expect(recovered.st_size == Int64(machine.disk))
            // Some temporary volumes account for holes as fully allocated blocks.
            if original.st_blocks * 512 < original.st_size / 2 {
                #expect(recovered.st_blocks * 512 < recovered.st_size / 2)
            }
        }
    }

    @Test(arguments: ["magic", "length", "padding", "metadata", "size", "trailing", "truncated"])
    func invalidArchiveIsRejectedBeforeExtraction(_ damage: String) throws {
        try fixture { source, file, stage in
            try VMArchive.write(machine: sample(), directory: source, to: file)
            var data = try #require(try file.readToEnd())
            switch damage {
            case "magic": data[0] = 0
            case "length": data[8] = 255
            case "padding": data[VMArchive.headerBytes - 1] = 1
            case "metadata":
                let range = try #require(data.range(of: Data("builder".utf8)))
                data.replaceSubrange(range, with: Data("../user".utf8))
            case "size":
                let range = try #require(data.range(of: Data("\"sizes\":[".utf8)))
                data[range.upperBound] = 57 // A valid JSON number that exceeds the actual payload.
            case "trailing": data.append(42)
            default: data.removeLast()
            }
            try file.truncate(atOffset: 0)
            try file.write(contentsOf: data)
            #expect(throws: Failure.self) { try VMArchive.extract(from: file, to: stage) }
            #expect(try fm.contentsOfDirectory(atPath: stage.path).isEmpty)
        }
    }

    @Test func rejectsOfflineKeysAndLinkedInputWithoutWriting() throws {
        try fixture { source, file, _ in
            var machine = sample()
            machine.account = Account(remoteLogin: true, autoLogin: false, offlineKeys: true)
            #expect(throws: Failure.self) { try VMArchive.write(machine: machine, directory: source, to: file) }
            let path = source.appendingPathComponent("disk.img")
            let target = source.appendingPathComponent("hardware-model")
            try fm.removeItem(at: path)
            try fm.createSymbolicLink(at: path, withDestinationURL: target)
            #expect(throws: Failure.self) { try VMArchive.write(machine: sample(), directory: source, to: file) }
            try fm.removeItem(at: path)
            try fm.linkItem(at: target, to: path)
            #expect(throws: Failure.self) { try VMArchive.write(machine: sample(), directory: source, to: file) }
            #expect(try file.seekToEnd() == 0)
        }
    }

    @Test func rejectsNonregularDescriptorsAndNeverOverwritesFiles() throws {
        try fixture { source, file, stage in
            let pipe = Pipe()
            #expect(throws: Failure.self) {
                try VMArchive.write(machine: sample(), directory: source, to: pipe.fileHandleForWriting)
            }
            #expect(throws: Failure.self) { try VMArchive.extract(from: pipe.fileHandleForReading, to: stage) }
            try VMArchive.write(machine: sample(), directory: source, to: file)
            #expect(throws: Failure.self) { try VMArchive.write(machine: sample(), directory: source, to: file) }
            let existing = stage.appendingPathComponent("disk.img")
            try Data("keep".utf8).write(to: existing)
            #expect(throws: Failure.self) { try VMArchive.extract(from: file, to: stage) }
            #expect(try Data(contentsOf: existing) == Data("keep".utf8))
        }
    }
}
