import Foundation
import Testing
@testable import SpookCore

func sample(_ name: String = "dev", firstBoot: Bool = false) -> Machine {
    Machine(name: name, guest: .macos, user: "builder", cpus: 2, memory: 4 * gib,
            disk: 32 * gib, mac: "02:00:00:00:00:01", subnet: "192.168.64", firstBoot: firstBoot)
}

// Each test owns its inputs, recorded outputs, and simulated remote operations.
private final class Terminal {
    var vm = sample()
    var state = "running"
    var requests = [Request]()
    var output = [String]()
    var events = [String]()
    var input = [String]()
    var image: Data?

    func run(_ arguments: [String]) throws {
        var cli = CLI()
        cli.output = { self.output.append($0) }
        cli.transport = { request, handle in
            self.requests.append(request)
            self.image = try handle?.readToEnd()
            if request.command == .run { self.state = "running" }
            if request.command == .stop { self.state = "stopped" }
            var rows = [Status(machine: self.vm, state: self.state)]
            if request.command == .ps { rows.append(Status(machine: sample("off"), state: "stopped")) }
            return Response(message: "ok", machines: rows)
        }
        cli.readPassword = { piped in
            guard piped, !self.input.isEmpty else { throw Failure("Unexpected password prompt") }
            return self.input.removeFirst()
        }
        cli.connect = { status, command, shutdown in
            self.events.append("ssh \(status.machine.user) " + command.joined(separator: "|"))
            if shutdown { self.state = "stopped" }
        }
        cli.portReady = { self.events.append("probe \($0)"); return true }
        cli.setupScript = { file, _ in
            self.events.append("setup \(String(decoding: try file.readToEnd() ?? Data(), as: UTF8.self))")
        }
        cli.authorize = { machine, secret in
            #expect(secret == "first")
            self.events.append("keys \(machine.user)")
        }
        cli.createAccount = { _, user, admin, password in
            #expect(admin == "first")
            #expect(password == "second")
            self.events.append("add \(user)")
        }
        try cli.run(arguments)
    }
}

@Suite("spook command line")
struct CLITests {
    @Test(arguments: ["", "-h", "--help", "help", "version", "--version"])
    func localCommands(_ verb: String) throws {
        let t = Terminal()
        try t.run(verb.isEmpty ? [] : [verb])
        #expect(t.requests.isEmpty)
        #expect(t.output.first?.contains(spookVersion) == true)
        #expect(t.output.first?.contains("Usage") == !verb.contains("version"))
    }

    private static let commands = [
        ("info", "info"), ("service status", "info"), ("image pull", "image"),
        ("create dev", "create"), ("run dev", "run"), ("inspect dev", "inspect"),
        ("pause dev", "pause"), ("resume dev", "resume"), ("ps", "ps"),
        ("stop dev --force", "stop"), ("rm dev --yes", "rm"),
        ("template list", "templateList"), ("template create gold --from dev", "templateCreate"),
        ("template rm dev --yes", "templateRemove"), ("snapshot list dev", "snapshotList"),
        ("snapshot create dev gold", "snapshotCreate"), ("snapshot restore dev gold --yes", "snapshotRestore"),
        ("snapshot rm dev gold --yes", "snapshotRemove")
    ]

    @Test func everyRequestHasACLIEntryPoint() {
        #expect(Set(Self.commands.map { $0.1 }) == Set(Request.Command.allCases.map(\.rawValue)))
    }

    @Test(arguments: commands)
    func dispatch(command: String, expected: String) throws {
        let t = Terminal()
        try t.run(command.components(separatedBy: " "))
        let request = try #require(t.requests.last)
        #expect(request.command.rawValue == expected)
        if command.contains("dev") { #expect(request.name == "dev") }
        if command.contains("gold") { #expect(request.source == "gold") }
        #expect(request.force == (command.contains("--yes") || command.contains("--force")))
        #expect(!t.output.isEmpty)
    }

    @Test(arguments: ["ps", "ps -a", "ps --all", "ps --json", "ps -a --json",
                      "network list", "network list --json", "inspect dev", "ip dev"])
    func inventory(_ command: String) throws {
        let t = Terminal()
        try t.run(command.components(separatedBy: " "))
        let text = t.output.joined(separator: "\n")
        let all = command.contains("-a") || command.hasPrefix("network")
        if command == "ip dev" { #expect(text == "192.168.64.10") }
        else if command == "inspect dev" {
            let status = try JSONDecoder().decode(Status.self, from: Data(text.utf8))
            #expect(status.machine.name == "dev")
        } else if command.contains("--json") {
            let rows = try JSONDecoder().decode([Status].self, from: Data(text.utf8))
            #expect(rows.map(\.machine.name) == (all ? ["dev", "off"] : ["dev"]))
        } else {
            #expect(text.contains("off") == all)
            #expect(text.contains("192.168.64.10"))
            #expect(text.contains("192.168.64.0/24") == command.hasPrefix("network"))
        }
    }

    @Test func createOptions() throws {
        let t = Terminal()
        try t.run(["create", "dev", "--cpus", "3", "--disk", "40G", "--memory", "5g",
                   "--auto-login", "--no-remote-login", "--user", "ci", "--full-name", "CI Builder"])
        let r = try #require(t.requests.last)
        #expect(r.guest == .macos && r.user == "ci")
        #expect(r.cpus == 3 && r.memory == 5 * gib && r.disk == 40 * gib)
        #expect(r.account?.fullName == "CI Builder")
        #expect(r.account?.autoLogin == true && r.account?.remoteLogin == false)
        try t.run(["create", "job", "--from", "base", "--ephemeral"])
        #expect(t.requests.last?.source == "base")
        #expect(t.requests.last?.ephemeral == true)
    }

    @Test(arguments: ["--image", "--ipsw"])
    func imageDescriptor(_ flag: String) throws {
        let t = Terminal()
        let file = try temporaryFile("image bytes")
        defer { try? FileManager.default.removeItem(at: file) }
        try t.run(["create", "dev", flag, file.path] + (flag == "--image" ? ["--os", "linux"] : []))
        #expect(t.image == Data("image bytes".utf8))
        #expect(t.requests.first?.guest == (flag == "--image" ? Guest.linux : Guest.macos))
    }

    @Test func unattendedFirstBoot() throws {
        let t = Terminal()
        let script = try temporaryFile("echo ok")
        defer { try? FileManager.default.removeItem(at: script) }
        t.vm.firstBoot = true
        t.vm.account = Account(remoteLogin: true, autoLogin: false, keys: ["public"])
        t.input = ["first"]
        try t.run(["run", "dev", "--timeout", "30", "--password-stdin", "--setup", script.path])
        #expect(t.requests.first(where: { $0.command == .run })?.password == "first")
        #expect(t.events == ["probe 192.168.64.10", "keys builder", "setup echo ok"])
        #expect(!t.output.joined().contains("first"))
        t.input = ["first", "first", "second"]
        t.vm.firstBoot = false
        try t.run(["provision", "dev", "--password-stdin"])
        try t.run(["account", "add", "dev", "--user", "test", "--password-stdin"])
        #expect(t.events.suffix(2) == ["keys builder", "add test"])
        #expect(t.input.isEmpty)
    }

    @Test func sshAndReadiness() throws {
        let t = Terminal()
        try t.run(["wait", "dev", "--timeout", "2"])
        try t.run(["ssh", "dev"])
        try t.run(["exec", "dev", "--", "printf", "a b", "--wait", "it's me"])
        #expect(t.events == ["probe 192.168.64.10", "ssh builder ", "ssh builder printf|a b|--wait|it's me"])
    }

    @Test(arguments: ["stop", "stop --ssh", "restart", "restart --ssh", "restart --force"])
    func lifecycle(_ command: String) throws {
        let t = Terminal()
        var argv = command.components(separatedBy: " ")
        argv.insert("dev", at: 1)
        try t.run(argv)
        #expect(t.state == (command.hasPrefix("restart") ? "running" : "stopped"))
        if command.contains("--ssh") {
            #expect(t.events == ["ssh builder /usr/bin/sudo|/sbin/shutdown|-h|now"])
            #expect(!t.requests.contains { $0.command == .stop })
        } else {
            #expect(t.requests.first(where: { $0.command == .stop })?.force == command.contains("--force"))
        }
    }

    @Test(arguments: ["unknown", "help extra", "version extra", "service start", "network", "image delete",
        "run", "wait dev --timeout 0", "run dev --timeout 86401", "stop dev --force --ssh",
        "restart dev --ssh --force", "rm dev --unknown", "snapshot restore dev s", "snapshot rm dev s",
        "template rm x", "template create gold", "exec dev --", "account add dev --user bob",
        "create dev --cpus 0", "create dev --memory 12", "create dev --disk 0G", "create dev --os linux",
        "create dev --os windows", "create dev --disk 8G --from gold", "create dev --user --auto-login",
        "create dev --os linux --auto-login --image disk", "ps --bad"])
    func invalidCommandHasNoSideEffects(_ line: String) {
        let t = Terminal()
        #expect(throws: Failure.self) { try t.run(line.components(separatedBy: " ")) }
        #expect(t.requests.isEmpty && t.events.isEmpty)
    }

    @Test func guardsBeforeChangingState() {
        let t = Terminal()
        t.vm.ephemeral = true
        #expect(throws: Failure.self) { try t.run(["restart", "dev", "--force"]) }
        #expect(throws: Failure.self) { try t.run(["run", "dev", "--password-stdin"]) }
        t.vm.account = Account(remoteLogin: false, autoLogin: false, keys: [])
        #expect(throws: Failure.self) { try t.run(["run", "dev", "--wait"]) }
        #expect(t.requests.allSatisfy { $0.command == .inspect })
    }
}

func temporaryFile(_ text: String) throws -> URL {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try Data(text.utf8).write(to: path)
    return path
}
