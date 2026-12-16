import Foundation

extension CLI {
    func create(_ name: String, _ args: inout Arguments) throws {
        var request = Request(command: .create, name: name)
        guard let guest = Guest(rawValue: try args.option("--os") ?? "macos") else { throw Failure("Choose macos or linux.") }
        request.guest = guest
        request.source = try args.option("--from")
        request.ephemeral = args.flag("--ephemeral")
        let user = try args.option("--user")
        request.user = user ?? "developer"
        let fullName = try args.option("--full-name")
        let auto = args.flag("--auto-login")
        let remote = !args.flag("--no-remote-login")
        var keys = [String]()
        while let path = try args.option("--ssh-key") { keys.append(try publicKey(path)) }
        if fullName != nil || auto || !remote || !keys.isEmpty || (request.source != nil && user != nil) {
            guard guest == .macos, remote || keys.isEmpty else { throw Failure("Account options require macOS. SSH keys require Remote Login.") }
            request.account = Account(fullName: fullName, remoteLogin: remote, autoLogin: auto, keys: keys)
        }
        if let value = try args.option("--cpus") {
            guard let n = Int(value), n > 0 else { throw Failure("CPU count must be positive.") }
            request.cpus = n
        }
        request.memory = try args.size("--memory")
        request.disk = try args.size("--disk")
        let path = try args.option(guest == .macos ? "--ipsw" : "--image")
        try args.end()
        if request.source != nil && (guest != .macos || path != nil || request.disk != nil) {
            throw Failure("Templates inherit disk and OS. Omit --os, --ipsw, --image and --disk.")
        }
        if guest == .linux && (path == nil || request.disk != nil) {
            throw Failure("Use --image with an installed ARM64 EFI disk and omit --disk.")
        }
        let image = try path.map { try FileHandle(forReadingFrom: URL(fileURLWithPath: $0)) }
        if request.source == nil { message(guest == .macos ? "Installing macOS for \(name)…" : "Importing \(name)…", .progress) }
        message(try send(request, image: image).message)
    }
}
