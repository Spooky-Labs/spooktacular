import Foundation
import GRPCCore
import GRPCNIOTransportHTTP2
import SwiftProtobuf

typealias ConnectService = Spooktacular_Server_V1alpha1_ServerService
typealias ConnectRunner = Spooktacular_Server_V1alpha1_GitHubRunnerService

struct ServerConnection: Sendable {
  let endpoint: String
  let runtime: ConnectRuntime

  static func parse(_ endpoint: String) throws -> URLComponents {
    guard endpoint.wholeMatch(of: #/https://[a-zA-Z0-9._-]+(:[0-9]{1,5})?/?/#) != nil,
      let url = URLComponents(string: endpoint), url.scheme == "https",
      let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
      url.path.isEmpty || url.path == "/", url.query == nil, url.fragment == nil,
      !endpoint.contains("%"), !endpoint.hasSuffix(":"), (1...65535).contains(url.port ?? 443)
    else { throw Failure("Use https://HOST[:PORT] without credentials, query or path.", code: 2) }
    return url
  }

  func validateEnrollment() throws {
    for file in ["", "host.key", "host.pem", "ca.pem"] {
      let path = file.isEmpty ? runtime.root.path : runtime.root.appendingPathComponent(file).path
      var info = stat()
      guard lstat(path, &info) == 0, info.st_uid == getuid(),
        info.st_mode & S_IFMT == (file.isEmpty ? S_IFDIR : S_IFREG),
        info.st_mode & (file.isEmpty || file == "host.key" ? 0o077 : 0o022) == 0
      else { throw Failure("Check enrollment at \(path). Use a private operator directory (0700) and host.key (0600).") }
    }
  }

  func profiles() throws -> [String: ConnectProfile] {
    let config = runtime.root.appendingPathComponent("profiles.json")
    guard FileManager.default.fileExists(atPath: config.path) else { return [:] }
    let data = try Data(contentsOf: config)
    let fields: Set<String> = ["kind", "image", "source", "instance", "resultOrigin", "os", "diskGiB", "allowUserData", "networkMode", "networkPolicy", "networkGroup"]
    guard let raw = try JSONSerialization.jsonObject(with: data) as? [String: [String: Any]],
      raw.values.allSatisfy({ fields.isSuperset(of: $0.keys) })
    else { throw Failure("Unsupported profile fields in profiles.json. Review the local profile configuration.") }
    for entry in raw.values where entry["networkPolicy"] != nil {
      guard let policy = entry["networkPolicy"] as? [String: Any] else { throw ConnectProblem.invalid }
      try NetworkPolicy.checkKeys(policy)
    }
    let profiles = try JSONDecoder().decode([String: ConnectProfile].self, from: data)
    guard profiles.count <= 64, profiles.allSatisfy({ name, profile in
      name.wholeMatch(of: #/[a-z][a-z0-9-]{0,62}/#) != nil && profile.validSource && profile.valid
    }) else { throw Failure("Check approved templates and HTTPS result origins in profiles.json.") }
    return profiles
  }

  func checkService(_ service: Response, profiles: [String: ConnectProfile]) throws {
    guard service.serviceVersion == spookVersion else {
      throw Failure("Install matching spook and spookd builds before connecting.")
    }
    if service.canShareOperatorDirectory != true,
      profiles.values.contains(where: { $0.kind == .job || $0.kind == .runner || $0.allowUserData == true }) {
      throw Failure("Job, runner and user-data profiles need a read-only share. Use a host with the same operator and service account or remove those profiles.")
    }
  }

  static func materialize(_ profiles: [String: ConnectProfile],
                          resolve: (OCIReference) async throws -> RegistryTemplate) async throws -> [String: ConnectProfile] {
    var local = profiles
    var cache: [String: RegistryTemplate] = [:]
    for (name, profile) in profiles {
      guard let image = profile.image else { continue }
      try Task.checkCancellation()
      let reference = try OCIReference(image)
      guard profile.validSource, let digest = reference.digest else { throw ConnectProblem.invalid }
      if cache[digest] == nil { cache[digest] = try await resolve(reference) }
      guard let template = cache[digest], template.digest == digest,
            template.template == OCIDigest.templateName(digest) else { throw ConnectProblem.denied }
      local[name]?.instance = template.instanceID
      local[name]?.source = template.template
    }
    return local
  }

  func run() async throws {
    let url = try Self.parse(endpoint)
    guard let host = url.host else { throw ConnectProblem.invalid }
    let root = runtime.root
    try validateEnrollment()
    let approved = try profiles()
    let fd = open(
      root.appendingPathComponent("lock").path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
    guard fd >= 0, flock(fd, LOCK_EX | LOCK_NB) == 0 else { if fd >= 0 { close(fd) }; throw Failure("Cannot lock the enrollment directory. Check spook connect status.") }
    defer { close(fd) }
    let daemon = try await runtime.service()
    try checkService(daemon, profiles: approved)
    let profiles = try await Self.materialize(approved, resolve: CLI().resolveTemplate)
    let control = try ConnectController(runtime: runtime, profiles: profiles)
    var intro = ConnectRequest()
    intro.hello.agentVersion = spookVersion
    intro.hello.capabilities = ["inventory", "drain", "fenced-v1", "live-interval-v1"]
    if daemon.networkModes?.contains("restricted") == true {
      intro.hello.capabilities.append("network-v2")
      if control.sharing.network == true && profiles.values.contains(where: {
        $0.kind == .launch && $0.networkPolicy?.services?.contains(where: { $0.tunnel == true }) == true
      }) { intro.hello.capabilities.append("private-service-v1") }
    }
    if daemon.networkModes != nil { intro.hello.capabilities.append("network-v1") }
    for (name, p) in profiles where p.available(on: daemon) {
      intro.hello.approvedProfileIds.append(name)
      intro.hello.profileSha256[name] = try p.digest
      intro.hello.profileKind[name] = p.kind.rawValue
      if let offer = p.offer { intro.hello.launchProfiles[name] = offer }
    }
    intro.hello.daemonVersion = spookVersion
    try await withThrowingDiscardingTaskGroup { group in
      defer { group.cancelAll() }
      group.addTask {
        guard control.sharing.ec2 == true else { return }
        while !Task.isCancelled {
          let value = await EC2Inventory.collect(network: control.sharing.network == true)
          await control.updateCloud(value)
          try await Task.sleep(for: .seconds(value == nil ? 60 : 300))
        }
      }
      group.addTask {
        while !Task.isCancelled {
          await control.reapJobs()
          try await Task.sleep(for: .seconds(5))
        }
      }
      try await connect(host: host, port: url.port ?? 443, hello: intro, control: control)
    }
  }

  private func connect(host: String, port: Int, hello: ConnectRequest, control: ConnectController) async throws {
    let root = runtime.root
    let heartbeat = root.appendingPathComponent("connected")
    try? FileManager.default.removeItem(at: heartbeat)
    defer { try? FileManager.default.removeItem(at: heartbeat) }
    var failures = 0
    while !Task.isCancelled {
      let start = Date()
      try validateEnrollment()
      let ca = try Data(contentsOf: root.appendingPathComponent("ca.pem"))
      let cert = try Data(contentsOf: root.appendingPathComponent("host.pem"))
      let key = try Data(contentsOf: root.appendingPathComponent("host.key"))
      do {
        try await withGRPCClient(
          transport: .http2NIOPosix(
            target: .dns(host: host, port: port),
            transportSecurity: .mTLS(
              certificateChain: [.bytes(Array(cert), format: .pem)],
              privateKey: .bytes(Array(key), format: .pem)
            ) {
              $0.trustRoots = .certificates([.bytes(Array(ca), format: .pem)])
            }
          )
        ) { client in
          let runner = ConnectRunner.Client(wrapping: client)
          let output = ConnectOutput()
          try await ConnectService.Client(wrapping: client).connect { writer in
            try await writer.write(hello)
            try await output.write { try await writer.write($0) }
          } onResponse: { response in
            try await session(response.messages, control: control, output: output, tunnel: { open in
              guard let port = try? await control.reserveService(open) else { return }
              try? await ServiceTunnel.run(ConnectService.Client(wrapping: client), open: open, port: port)
              await control.releaseService(open.ticket)
            }) { request in
              var options = CallOptions.defaults
              options.timeout = .seconds(40)
              return try await runner.fetchJitConfig(request, options: options).guestTicket
            }
          }
        }
      } catch is CancellationError { throw CancellationError() } catch {
        FileHandle.standardError.write(
          Data("Server stream unavailable. Check enrollment and local service. Retrying.\n".utf8))
      }
      try? FileManager.default.removeItem(at: heartbeat)
      failures = -start.timeIntervalSinceNow > 30 ? 0 : min(5, failures + 1)
      try await Task.sleep(for: .milliseconds(Int.random(in: 500...(1000 << failures))))
    }
  }

  // End the whole session when either side terminates. Wait for inventory
  // and command work to stop before resetting the controller for a reconnect.
  func session<Messages: AsyncSequence & Sendable>(
    _ messages: Messages, control: ConnectController, output: ConnectOutput,
    tunnel: @escaping @Sendable (ServiceInvitation) async -> Void = { _ in }, fetch: @escaping ConnectDeliver
  ) async throws where Messages.Element == ConnectService.Method.Connect.Output {
    defer { output.finish() }
    do {
      try await withThrowingTaskGroup(of: Void.self) { group in
        defer { group.cancelAll() }
        group.addTask {
          try await output.sampling.run {
            let report = try await control.snapshot()
            try Task.checkCancellation()
            try await output.report(report)
            try Data(endpoint.utf8).write(to: runtime.root.appendingPathComponent("connected"), options: .atomic)
          }
        }
        group.addTask {
          try await withThrowingDiscardingTaskGroup { commands in
            defer { commands.cancelAll() }
            var welcomed = false
            for try await message in messages {
              try Task.checkCancellation()
              switch message.event {
              case .welcome(let welcome) where !welcomed && !welcome.sessionID.isEmpty:
                welcomed = true
                try await control.begin(welcome.sessionID, sampling: output.sampling)
                output.sampling.update(welcome.snapshotIntervalSeconds)
              case .sampling(let sampling) where welcomed:
                output.sampling.update(sampling.intervalSeconds)
              case .openService(let invitation) where welcomed:
                commands.addTask { await tunnel(invitation) }
              case .command(let command) where welcomed:
                try await output.reserveCommand()
                commands.addTask {
                  defer { output.releaseCommand() }
                  await control.handle(command, output: output, fetch: fetch)
                }
              default: throw ConnectProblem.invalid
              }
            }
          }
        }
        try await group.next()
      }
    } catch {
      await control.end()
      throw error
    }
    await control.end()
  }
}
