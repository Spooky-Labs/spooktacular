import Foundation
import Noora

extension CLI {
    /// Resolves creation settings, validates OS-specific inputs, and hands any open image to the daemon.
    ///
    /// A dry run validates client arguments without asking the daemon to open the destination or install a guest.
    mutating func create(_ options: Spook.Create) throws {
        var o = options
        let defaults = try settings.defaults(profile: o.profile)
        if o.interactive {
            guard !noInput, !asJSON, colors.stdoutTTY, isatty(STDIN_FILENO) == 1 else {
                throw Failure("Interactive creation needs a terminal. Use create NAME with flags.", code: 2)
            }
            try prompt(&o, defaults: defaults)
        }
        guard let name = o.name, validIdentifier(name), let guest = Guest(rawValue: o.os ?? "macos") else {
            throw Failure("Supply a valid VM name and choose macos or linux.", code: 2)
        }
        let user = o.user ?? defaults["user"]
        var request = Request(command: o.storage == nil ? .create : .createPlaced, name: name, guest: guest, user: user ?? "developer", storageMount: o.storage)
        if o.networkAddress != nil || o.networkPolicy != nil || o.network != nil || o.networkGroup != nil {
            guard let mode = GuestNetwork.Mode(rawValue: o.network ?? "shared") else {
                throw Failure("Choose shared, restricted, dual, host-only, private, or none for --network.", code: 2)
            }
            let policy = try o.networkPolicy.map { try NetworkPolicy.load(URL(fileURLWithPath: $0)) }
            let network = GuestNetwork(mode: mode, group: o.networkGroup, policy: policy, address: o.networkAddress)
            try network.validate()
            request.network = network
        }
        if let mount = o.storage {
            try validateMountPath(mount)
            try request.network?.mode.validateDedicatedStorage()
            guard !o.ephemeral else { throw Failure("Dedicated VM storage requires a persistent guest.", code: 2) }
        }
        if !o.keys.isEmpty && !o.offlineKeys {
            throw Failure("Use --offline-keys with --ssh-key to stage public keys before boot.", code: 2)
        }
        if o.offlineKeys && (o.keys.isEmpty || guest != .macos || o.noRemoteLogin) {
            throw Failure("--offline-keys requires --ssh-key and a fresh macOS guest with Remote Login.", code: 2)
        }
        let keys = try o.keys.map(publicKey)
        let script: Data?
        if let path = o.userData {
            guard guest == .macos else { throw Failure("--user-data requires a fresh macOS guest.", code: 2) }
            script = try GuestScript.read(path)
        } else {
            script = nil
        }
        var files: GuestFiles?
        if script != nil || o.offlineKeys {
            request.command = o.offlineKeys ? .createOfflineKeys : .createUserData
            files = GuestFiles(script: script, keys: keys)
            try files?.validate()
        }
        guard o.ifSourceInstance == nil || o.from != nil else { throw Failure("--if-source-instance requires --from.", code: 2) }
        request.expectedInstance = o.ifSourceInstance
        request.source = o.from
        request.ephemeral = o.ephemeral
        var remote: OCIReference?
        if let source = o.from, source.contains("/") {
            remote = try OCIReference(source)
            guard o.ifSourceInstance == nil else {
                throw Failure("Use a sha256 digest to pin a registry image. --if-source-instance is for local templates.", code: 2)
            }
        }
        guard validIdentifier(request.user), remote != nil || (o.from.map(validIdentifier) ?? true) else {
            throw Failure("Invalid user or template.", code: 2)
        }
        // A saved default must not implicitly replace the template's account or Remote Login setting.
        if o.fullName != nil || o.autoLogin || o.noRemoteLogin || !o.keys.isEmpty || (o.from != nil && o.user != nil) {
            guard guest == .macos else { throw Failure("Account options require macOS.", code: 2) }
            request.account = Account(fullName: o.fullName, remoteLogin: !o.noRemoteLogin, autoLogin: o.autoLogin,
                                      offlineKeys: o.offlineKeys ? true : nil)
        }
        request.cpus = o.cpus ?? defaults["cpus"].flatMap(Int.init)
        if let cpu = request.cpus, cpu <= 0 { throw Failure("CPU count must be positive.", code: 2) }
        request.memory = try (o.memory ?? defaults["memory"]).map(Settings.size)
        if o.from != nil {
            guard guest == .macos, o.ipsw == nil, o.image == nil, o.disk == nil else {
                throw Failure("Templates inherit disk and OS. Omit --os, --ipsw, --image and --disk.")
            }
        } else if guest == .linux {
            guard o.image != nil, o.ipsw == nil, o.disk == nil else { throw Failure("Linux requires --image and inherits its disk size.") }
        } else {
            guard o.image == nil else { throw Failure("Use --ipsw for a macOS restore image.") }
            request.disk = try (o.disk ?? defaults["disk"]).map(Settings.size)
        }
        let image = try (o.ipsw ?? o.image).map { try FileHandle(forReadingFrom: URL(fileURLWithPath: $0)) }
        defer { try? image?.close() }
        if dryRun {
            let target = o.storage.map { " on \($0)" } ?? ""
            var staging = script == nil ? "" : " and stage a first-boot script as guest root"
            if o.offlineKeys { staging += " and install SSH public keys before boot" }
            if files != nil { staging += " (requires sudo)" }
            let notice = o.storage.map { " Storage access unverified. Run spook doctor --storage \($0) to check an existing folder." } ?? ""
            return try result("Would create \(name) from \(o.from ?? guest.rawValue)\(target)\(staging).\(notice)")
        }
        if let remote {
            let cli = self
            pending = {
                let resolved = try await cli.resolveTemplate(remote)
                try Task.checkCancellation()
                request.source = resolved.template
                request.expectedInstance = resolved.instanceID
                try cli.install(request, image: nil, files: files)
            }
            return
        }
        if o.from == nil { message(guest == .macos ? "Installing macOS for \(name)…" : "Importing \(name)…", .progress) }
        try install(request, image: image, files: files)
    }

    private func prompt(_ o: inout Spook.Create, defaults: [String:String]) throws {
        let styled = colors.mode != .never && colors.environment["NO_COLOR"] == nil && colors.environment["TERM"] != "dumb"
        func ask(_ label: String, _ value: String = "") throws -> String {
            output(label + (value.isEmpty ? "" : " [\(value)]"))
            guard let input = readLine() else { throw Failure("Creation cancelled.") }
            return input.isEmpty ? value : input
        }
        if o.name == nil { o.name = try ask("VM name") }
        if o.os == nil && o.from == nil {
            let choice = styled ? Noora().singleChoicePrompt(question: "Source", options: ["macos","linux","template"]) :
                try ask("Source (macos/linux/template)", "macos")
            if choice == "template" { o.from = try ask("Template name") }
            else { o.os = choice }
        }
        if o.os == "linux", o.image == nil { o.image = try ask("Installed EFI disk path") }
        if o.cpus == nil {
            guard let n = Int(try ask("Virtual CPUs", defaults["cpus"] ?? "4")) else { throw Failure("Enter a whole CPU count.") }
            o.cpus = n
        }
        if o.memory == nil { o.memory = try ask("Memory", defaults["memory"] ?? "\(Machine.defaultMemoryGiB)G") }
        if o.os == "linux" {
            if o.user == nil { o.user = try ask("Existing Linux user", defaults["user"] ?? "ubuntu") }
        } else if o.from == nil {
            if o.disk == nil { o.disk = try ask("Disk size", defaults["disk"] ?? "64G") }
            if !o.noRemoteLogin && o.keys.isEmpty {
                o.noRemoteLogin = styled ? !Noora().yesOrNoChoicePrompt(question: "Enable Remote Login?") :
                    try ask("Enable Remote Login? (y/n)", "y").lowercased() == "n"
            }
        }
    }
}
