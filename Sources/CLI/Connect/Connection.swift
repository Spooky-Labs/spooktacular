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
    let fields: Set<String> = ["kind", "source", "instance", "resultOrigin"]
    guard let raw = try JSONSerialization.jsonObject(with: data) as? [String: [String: Any]],
      raw.values.allSatisfy({ fields.isSuperset(of: $0.keys) })
    else { throw Failure("Unsupported profile fields in profiles.json. Review the local profile configuration.") }
    let profiles = try JSONDecoder().decode([String: ConnectProfile].self, from: data)
    guard profiles.count <= 64, profiles.allSatisfy({ name, profile in
      name.wholeMatch(of: #/[a-z][a-z0-9-]{0,62}/#) != nil && validIdentifier(profile.source) && profile.valid
    }) else { throw Failure("Check approved templates and HTTPS result origins in profiles.json.") }
    return profiles
  }

  func checkService(_ service: Response, profiles: [String: ConnectProfile]) throws {
    guard service.serviceVersion == spookVersion else {
      throw Failure("Install matching spook and spookd builds before connecting.")
    }
    if service.canShareOperatorDirectory != true,
      profiles.values.contains(where: { $0.kind == .job || $0.kind == .runner }) {
      throw Failure("Job and runner profiles need a read-only share. Use a host with the same operator and service account or remove those profiles.")
    }
  }

  func run() async throws {
    let url = try Self.parse(endpoint)
    guard let host = url.host else { throw ConnectProblem.invalid }
    let root = runtime.root
    try validateEnrollment()
    let profiles = try profiles()
    let fd = open(
      root.appendingPathComponent("lock").path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
    guard fd >= 0, flock(fd, LOCK_EX | LOCK_NB) == 0 else { if fd >= 0 { close(fd) }; throw Failure("Cannot lock the enrollment directory. Check spook connect status.") }
    defer { close(fd) }
    let control = try ConnectController(runtime: runtime, profiles: profiles)
    var intro = ConnectRequest()
    intro.hello.agentVersion = spookVersion
    intro.hello.capabilities = ["inventory", "drain", "fenced-v1"]
    for (name, p) in profiles {
      intro.hello.approvedProfileIds.append(name)
      intro.hello.profileSha256[name] = try p.digest
      intro.hello.profileKind[name] = p.kind.rawValue
    }
    try await checkService(runtime.service(), profiles: profiles)
    let expiry = Task {
      while !Task.isCancelled {
        await control.reapJobs()
        try await Task.sleep(for: .seconds(5))
      }
    }
    defer { expiry.cancel() }
    intro.hello.daemonVersion = spookVersion
    let hello = intro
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
            target: .dns(host: host, port: url.port ?? 443),
            transportSecurity: .mTLS(
              certificateChain: [.bytes(Array(cert), format: .pem)],
              privateKey: .bytes(Array(key), format: .pem)
            ) {
              $0.trustRoots = .certificates([.bytes(Array(ca), format: .pem)])
            }
          )
        ) { client in
          let runner = ConnectRunner.Client(wrapping: client)
          let (events, out) = AsyncStream<ConnectRequest>.makeStream(bufferingPolicy: .bufferingOldest(32))
          try await ConnectService.Client(wrapping: client).connect { writer in
            try await writer.write(hello)
            for await event in events { try await writer.write(event) }
          } onResponse: { response in
            defer { out.finish() }
            try await withThrowingDiscardingTaskGroup { group in
              defer { group.cancelAll() }
              var welcomed = false
              for try await message in response.messages {
                switch message.event {
                case .welcome(let w) where !welcomed && !w.sessionID.isEmpty:
                  welcomed = true
                  await control.begin(w.sessionID)
                  let interval = max(2, min(10, Int(w.snapshotIntervalSeconds)))
                  group.addTask {
                    do {
                      while !Task.isCancelled {
                        let report = try await control.snapshot()
                        guard case .enqueued = out.yield(report) else { break }
                        try Data(endpoint.utf8).write(to: heartbeat, options: .atomic)
                        try await Task.sleep(for: .seconds(interval))
                      }
                    } catch { out.finish() }
                  }
                case .command(let c) where welcomed:
                  try Task.checkCancellation()
                  group.addTask {
                    await control.handle(c, output: out) { request in
                      var options = CallOptions.defaults
                      options.timeout = .seconds(40)
                      return try await runner.fetchJitConfig(request, options: options)
                        .guestTicket
                    }
                  }
                default: throw ConnectProblem.invalid
                }
              }
            }
          }
        }
      } catch is CancellationError { throw CancellationError() } catch {
        FileHandle.standardError.write(
          Data("Server stream unavailable. Check enrollment and local service. Retrying.\n".utf8))
      }
      try? FileManager.default.removeItem(at: heartbeat)
      await control.end()
      failures = -start.timeIntervalSinceNow > 30 ? 0 : min(5, failures + 1)
      try await Task.sleep(for: .milliseconds(Int.random(in: 500...(1000 << failures))))
    }
  }
}
