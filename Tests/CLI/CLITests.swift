import Foundation
import Testing
@testable import SpookCore

// Each test owns its inputs, recorded outputs, and simulated service operations.
private final class Terminal {
    var colors = TerminalColors(environment: [:], stdoutTTY: false, stderrTTY: false)
    var vm = sample()
    var state = "running"
    var requests = [Request]()
    var output = [String]()
    var input = [String]()
    var image: Data?
    var staged: GuestFiles?

    func run(_ arguments: [String]) throws {
        var cli = testCLI()
        cli.colors = colors
        cli.output = { self.output.append($0) }
        cli.transport = { request, handle, writer in
            self.requests.append(request)
            #expect((writer != nil) == request.command.stagesGuestFiles)
            if let writer { self.staged = try writer.takePayload() }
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
        try cli.run(arguments)
    }
}

@Suite("spook command line")
struct CLITests {
    @Test(arguments: [("running", "38;2;89;255;215"), ("paused", "33"), ("stopped", "90"),
                      ("starting", "36"), ("stopping", "36"), ("pausing", "36"),
                      ("resuming", "36"), ("transitioning", "36"), ("error", "31")])
    func statusColorsPreserveTable(state: String, code: String) throws {
        let t = Terminal()
        t.state = state
        t.vm = sample("running")
        try t.run(["ps", "-a", "--color=always"])
        let colored = t.output.joined(separator: "\n")
        #expect(colored.hasPrefix("\u{1b}[1;90mNAME"))
        #expect(colored.contains("\nrunning  macos  \u{1b}[\(code)m\(state)\u{1b}[0m"))
        t.output = []
        t.colors.stdoutTTY = true
        try t.run(["--color", "never", "ps", "-a"])
        let stripped = colored.replacingOccurrences(of: "\u{1b}\\[[0-9;]+m", with: "", options: .regularExpression)
        #expect(stripped == t.output.joined(separator: "\n"))
    }

    @Test func terminalDetection() throws {
        let t = Terminal()
        t.colors.stderrTTY = true
        #expect(t.colors.diagnostic(Failure("oops")) == "\u{1b}[31mspook: oops\u{1b}[0m\n")
        #expect(t.colors.paint("ok", .success) == "ok")
        t.colors.stdoutTTY = true
        t.colors.stderrTTY = false
        #expect(t.colors.diagnostic(Failure("oops")) == "spook: oops\n")
        #expect(t.colors.paint("ok", .success) == "\u{1b}[32mok\u{1b}[0m")
        t.colors.environment = ["TERM": "xterm-256color"]
        #expect(t.colors.paint("ok", .success) == "\u{1b}[38;5;86mok\u{1b}[0m")
        t.colors.environment["COLORTERM"] = "truecolor"
        #expect(t.colors.paint("ok", .success) == "\u{1b}[38;2;89;255;215mok\u{1b}[0m")
        t.colors.environment["NO_COLOR"] = "1"
        try t.run(["--color", "auto", "create", "dev"])
        #expect(t.output == ["Installing macOS for dev…", "ok"])
        t.output = []
        try t.run(["--color", "always", "create", "dev"])
        #expect(t.output == ["\u{1b}[36mInstalling macOS for dev…\u{1b}[0m", "\u{1b}[38;2;89;255;215mok\u{1b}[0m"])
        t.colors.environment = ["TERM": "dumb"]
        #expect(t.colors.paint("ok", .success) == "ok")
    }

    @Test func colorOptionScope() throws {
        let t = Terminal()
        for args in [["--color"], ["--color=invalid"], ["ps", "--color=always", "--color", "never"]] {
            #expect(throws: Failure.self) { try t.run(args) }
        }
        #expect(t.requests.isEmpty)
    }

    @Test func serviceStatusHighlightsOnlyStatusFields() throws {
        var cli = testCLI()
        let report = """
        Service          spookd \(spookVersion) online
        Virtualization   entitled
        vmnet            missing entitlement
        Active machines  1
        Storage          /Volumes/online
        """
        cli.transport = { _, _, _ in Response(message: report) }
        var output = ""
        cli.output = { output = $0 }
        try cli.run(["service", "status", "--color=always"])
        #expect(output == """
        Service          spookd \(spookVersion) \u{1b}[38;2;89;255;215monline\u{1b}[0m
        Virtualization   \u{1b}[38;2;89;255;215mentitled\u{1b}[0m
        vmnet            \u{1b}[31mmissing entitlement\u{1b}[0m
        Active machines  1
        Storage          /Volumes/online
        """)
        try cli.run(["service", "status", "--color=never"])
        #expect(output == report)
    }

    @Test(arguments: ["ps --json", "network list --json", "inspect dev", "ip dev",
                      "image pull", "template list", "snapshot list dev", "--version"])
    func plainDataEvenWhenForced(_ command: String) throws {
        let t = Terminal()
        try t.run(["--color", "always"] + command.components(separatedBy: " "))
        let text = t.output.joined(separator: "\n")
        #expect(!text.isEmpty && !text.contains("\u{1b}"))
        if command.contains("--json") || command.hasPrefix("inspect") {
            _ = try JSONSerialization.jsonObject(with: Data(text.utf8))
        }
    }

    @Test(arguments: ["", "-h", "--help", "help", "version", "--version"])
    func localCommands(_ verb: String) throws {
        let t = Terminal()
        try t.run(verb.isEmpty ? [] : [verb])
        #expect(t.requests.isEmpty)
        #expect(t.output.first?.contains(spookVersion) == true)
        #expect(t.output.first?.contains("Usage") == !verb.contains("version"))
    }

    private static let commands = [
        ("install cancel dev", "installCancel"),
        ("doctor --storage /Volumes/One", "storageCheck"),
        ("create dev --storage /Volumes/One", "createPlaced"),
        ("create dev --user-data SCRIPT --no-remote-login", "createUserData"),
        ("create dev --offline-keys --ssh-key INPUT --storage /Volumes/One", "createOfflineKeys"),
        ("storage attach dev --storage /Volumes/One", "storageAttach"),
        ("storage move dev --storage /Volumes/One --yes", "storageMove"),
        ("storage detach dev --yes", "storageDetach"),
        ("disk inspect dev", "diskInspect"), ("run dev --volume cache", "run"),
        ("volume create cache --size 2G", "volumeCreate"), ("volume list", "volumeList"),
        ("volume rm cache --yes", "volumeRemove"),
        ("info", "info"), ("service status", "info"), ("image pull", "image"),
        ("create dev", "create"), ("run dev", "run"), ("inspect dev", "inspect"),
        ("network set dev --network none", "networkSet"),
        ("suspend dev", "suspend"), ("suspend dev --discard", "discardState"),
        ("pause dev", "pause"), ("resume dev", "resume"), ("ps", "ps"),
        ("stop dev --force", "stop"), ("rm dev --yes", "rm"),
        ("template list", "templateList"), ("template create gold --from dev", "templateCreate"),
        ("template rm dev --yes", "templateRemove"), ("snapshot list dev", "snapshotList"),
        ("snapshot create dev gold", "snapshotCreate"), ("snapshot restore dev gold --yes", "snapshotRestore"),
        ("snapshot rm dev gold --yes", "snapshotRemove"),
        ("image list", "images"), ("image rm macOS-27A.ipsw --yes", "imageRemove"),
        ("system df", "diskUsage"), ("system prune --yes", "prune"),
        ("config set storage.path /Volumes/test", "storage")
    ]

    // Events and progress are asynchronous. OCI transfers exercise multiple calls in OCIIntegrationTests.
    @Test func dispatchTableCoversSynchronousCommands() {
        let separate = ["events", "progress", "templateExport", "templateImport"]
        #expect(Set(Self.commands.map { $0.1 }).union(separate) == Set(Request.Command.allCases.map(\.rawValue)))
    }

    @Test(.serialized, arguments: commands)
    func dispatch(command: String, expected: String) throws {
        let t = Terminal()
        let file: URL? = switch expected {
        case "createUserData": try temporaryFile("echo private-token")
        case "createOfflineKeys": try temporaryFile("ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA")
        default: nil
        }
        defer { if let file { try? FileManager.default.removeItem(at: file) } }
        do { try t.run(command.components(separatedBy: " ").map { ["SCRIPT", "INPUT"].contains($0) ? file?.path ?? "" : $0 }) }
        catch let error as Failure where expected == "storageCheck" && error.code == 3 {
            // The simulated service has no entitlement or disk metrics.
            #expect(t.output.contains { $0.contains("Dedicated storage read access") })
        }
        let request = try #require(t.requests.last)
        #expect(request.command.rawValue == expected)
        #expect(t.requests.filter { $0.command == request.command }.count == 1)
        if let file {
            #expect(request.account?.remoteLogin == (expected == "createOfflineKeys"))
            let encoded = String(decoding: try JSONEncoder().encode(request), as: UTF8.self)
            #expect(!encoded.contains("private-token") && !encoded.contains(file.lastPathComponent))
            if expected == "createUserData" {
                #expect(t.staged?.script == Data("echo private-token".utf8))
                #expect(t.staged?.keys.isEmpty == true)
            }
        }
        if request.command.stagesGuestFiles || [.image, .create, .createPlaced].contains(request.command) {
            #expect(request.operation != nil)
        }
        if command.contains("dev") { #expect(request.name == "dev") }
        if command.contains("gold") { #expect(request.source == "gold") }
        if expected == "run" {
            #expect(request.volumes == (command.contains("--volume") ? ["cache"] : nil))
        }
        if command.contains("--storage") { #expect(request.storageMount == "/Volumes/One") }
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

    @Test(.tags(.storage), arguments: [
        ["create", "dev", "--storage", "/dev/disk2"],
        ["create", "dev", "--storage", "/Volumes/A", "--ephemeral"],
        ["storage", "move", "dev", "--storage", "/Volumes/A"],
        ["storage", "detach", "dev"]
    ])
    func rejectsUnsafeStorageChangeBeforeDispatch(_ args: [String]) {
        let terminal = Terminal()
        #expect(throws: Failure.self) { try terminal.run(args) }
        #expect(terminal.requests.isEmpty)
    }

    @Test(.tags(.storage), arguments: [("attach", Request.Command.storageAttach),
                                       ("move", .storageMove), ("detach", .storageDetach)])
    func storagePreview(_ action: String, _ expected: Request.Command) throws {
        let terminal = Terminal()
        let options = action == "detach" ? [] : ["--storage", "/Volumes/A"]
        try terminal.run(["--dry-run", "storage", action, "dev"] + options)
        try #require(terminal.requests.count == 1)
        let request = terminal.requests[0]
        #expect(request.command == expected)
        #expect(request.name == "dev")
        #expect(request.storageMount == options.last)
        #expect(request.dryRun == true)
        #expect(!request.force)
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

    @Test func offlineAccessSkipsRuntimeProvisioning() throws {
        let key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
        let file = try temporaryFile(key + " workstation")
        defer { try? FileManager.default.removeItem(at: file) }
        let t = Terminal()
        let error = try #require(throws: Failure.self) { try t.run(["create", "dev", "--ssh-key", file.path]) }
        #expect(error.code == 2)
        #expect(error.localizedDescription.contains("--offline-keys"))
        let create = ["create", "dev", "--user", "builder", "--offline-keys"]
        for extra in [[], ["--ssh-key", file.path, "--no-remote-login"], ["--ssh-key", file.path, "--os", "linux"]] {
            #expect(throws: Failure.self) { try t.run(create + extra) }
        }
        try t.run(create + ["--ssh-key", file.path, "--dry-run"])
        #expect(t.requests.isEmpty)
        #expect(t.output.joined().contains("install SSH public keys before boot (requires sudo)"))
        try t.run(create + ["--ssh-key", file.path])
        let request = try #require(t.requests.first { $0.command == .createOfflineKeys })
        #expect(request.account?.offlineKeys == true && request.account?.remoteLogin == true)
        #expect(t.staged?.keys == [key])
        #expect(t.staged?.script == nil)
        #expect(!String(decoding: try JSONEncoder().encode(request), as: UTF8.self).contains(key))
        t.vm.account = request.account
        t.vm.firstBoot = true
        t.input = ["first"]
        t.state = "stopped"
        try t.run(["run", "dev", "--password-stdin"])
        #expect(t.state == "running" && t.requests.suffix(2).map(\.command) == [.inspect, .run])
        #expect(!t.output.joined().contains(key))
    }

    @Test(.tags(.storage)) func firstBootScriptPreview() throws {
        let file = try temporaryFile("echo private-input")
        defer { try? FileManager.default.removeItem(at: file) }
        let terminal = Terminal()
        try terminal.run(["create", "dev", "--from", "base", "--user-data", file.path,
                          "--storage", "/Volumes/One", "--no-remote-login", "--dry-run", "--no-input"])
        #expect(terminal.requests.isEmpty)
        let text = terminal.output.joined()
        #expect(text.contains("from base on /Volumes/One and stage a first-boot script as guest root"))
        #expect(text.contains("requires sudo") && text.contains("Storage access unverified"))
        #expect(!text.contains("private-input") && !text.contains(file.lastPathComponent))
    }

    @Test(.tags(.storage)) func storagePathsAreCheckedBeforeDispatch() throws {
        let terminal = Terminal()
        try terminal.run(["--dry-run", "create", "dev", "--storage", "/Volumes/One"])
        #expect(terminal.requests.isEmpty)
        #expect(terminal.output.joined().contains("Storage access unverified"))
        #expect(throws: Failure.self) { try terminal.run(["doctor", "--storage", "/"]) }
        #expect(terminal.requests.isEmpty)
    }

    @Test func negativeSizeHasUsefulDiagnostic() throws {
        let error = try #require(throws: Failure.self) {
            try Terminal().run(["create", "dev", "--disk", "-5G"])
        }
        #expect(error.code == 2)
        #expect(error.localizedDescription.contains("--disk requires a positive value"))
    }

    @Test("JSON stop reports the confirmed outcome", arguments: [false, true], [false, true])
    func shutdownResult(force: Bool, removed: Bool) throws {
        var cli = testCLI()
        var output = [String]()
        var commands = [Request.Command]()
        cli.output = { output.append($0) }
        cli.transport = { request, _, _ in
            commands.append(request.command)
            if request.command == .stop {
                #expect(request.force == force)
                return Response(message: force ? (removed ? "Removed dev." : "Stopped dev.") : "Requested shutdown of dev.")
            }
            return Response(machines: removed ? [] : [Status(machine: sample(), state: "stopped")])
        }
        try cli.run(["stop", "dev", "--json"] + (force ? ["--force"] : []))
        #expect(commands == (force ? [.stop] : [.stop, .ps]))
        #expect(output.count == 1)
        let line = try #require(output.first)
        let result = try JSONDecoder().decode([String: String].self, from: Data(line.utf8))
        #expect(result == ["message": removed ? "Removed dev" : "Stopped dev"])
    }

    @Test func nativeShutdownTimeoutDoesNotEscalate() throws {
        var cli = testCLI()
        cli.asJSON = true
        var requests = [Request]()
        cli.transport = { request, _, _ in
            requests.append(request)
            return Response(machines: [Status(machine: sample(), state: "running")])
        }
        let error = try #require(throws: Failure.self) {
            try cli.shutdown("dev", force: false, timeout: 0)
        }
        #expect(error.localizedDescription.contains("confirmation dialog"))
        #expect(requests.map(\.command) == [.stop, .ps])
        #expect(!requests.contains { $0.force })
    }

    @Test(arguments: ["stop", "restart", "restart --force"])
    func lifecycle(_ command: String) throws {
        let t = Terminal()
        var argv = command.components(separatedBy: " ")
        argv.insert("dev", at: 1)
        try t.run(argv)
        #expect(t.state == (command.hasPrefix("restart") ? "running" : "stopped"))
        #expect(t.requests.first(where: { $0.command == .stop })?.force == command.contains("--force"))
    }

    @Test(arguments: ["unknown", "help extra", "version extra", "service start", "network", "image delete",
        "ps --interval nan", "top --interval 0", "create --interactive --no-input", "image rm x",
        "rm dev --no-input", "run --dry-run dev", "run", "rm dev --unknown",
        "snapshot restore dev s", "snapshot rm dev s", "template rm x", "template create gold",
        "create dev --cpus 0", "create dev --memory 12", "create dev --disk 0G", "create dev --os linux",
        "create dev --os windows", "create dev --disk 8G --from gold", "create dev --user --auto-login",
        "create dev --os linux --auto-login --image disk", "ps --bad"])
    func invalidCommandHasNoSideEffects(_ line: String) {
        let t = Terminal()
        #expect(throws: Failure.self) { try t.run(line.components(separatedBy: " ")) }
        #expect(t.requests.isEmpty)
    }

    @Test("Retired guest operations fail during parsing", arguments: [
        "ssh dev", "exec dev -- true", "cp dev:/tmp/test .", "wait dev", "provision dev",
        "account add dev --user bob", "environment run setup.json --name dev", "run oci://example.org/runner:1 --name dev", "run dev --wait",
        "run dev --wait-authenticated", "run dev --setup setup.sh", "run dev --ssh-key file",
        "run dev --timeout 10", "stop dev --ssh", "restart dev --ssh", "doctor --guest dev",
        "stats --guest", "top --guest"
    ])
    func retiredGuestCommands(_ line: String) throws {
        var cli = testCLI()
        let error = try #require(throws: Failure.self) {
            _ = try cli.parse(line.components(separatedBy: " "))
        }
        #expect(error.code == 2)
        #expect(error.localizedDescription.contains("Unknown command") ||
                error.localizedDescription.contains("Unknown option"))
    }

    @Test func guardsBeforeChangingState() {
        let t = Terminal()
        t.vm.ephemeral = true
        #expect(throws: Failure.self) { try t.run(["restart", "dev", "--force"]) }
        #expect(throws: Failure.self) { try t.run(["run", "dev", "--password-stdin"]) }
        #expect(t.requests.map(\.command) == [.inspect, .inspect])
    }
}
