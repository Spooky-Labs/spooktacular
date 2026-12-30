import Foundation
import SwiftProtobuf

typealias ConnectJob = Spooktacular_Server_V1alpha1_Job

/// The only route from a server assignment to a local VM. The host supplies
/// template identities and paths. The peer never supplies CLI arguments.
struct ConnectRuntime: Sendable {
  let root: URL
  var transport: @Sendable (Request, ContinuousClock.Instant) async throws -> Response = sendAsyncRequest

  private func request(_ message: Request, seconds: Int = 30) async throws -> Response {
    try Task.checkCancellation()
    let response = try await transport(message.wireRequest, .now + .seconds(seconds))
    return try response.checked()
  }

  func service() async throws -> Response { try await request(Request(command: .info)) }
  func inventory() async throws -> [Status] { try await request(Request(command: .ps)).machines }

  func jobDirectory(_ instance: UUID) -> URL {
    root.appendingPathComponent("job-" + instance.uuidString, isDirectory: true)
  }

  func cloneJob(_ profile: ConnectProfile, id: String, job: ConnectJob) async throws -> Machine {
    guard profile.kind == .job, let origin = profile.resultOrigin,
      job.resultURL == origin + "/v1/results/" + id,
      job.resultToken.wholeMatch(of: #/[0-9a-f]{64}/#) != nil,
      job.userData.count <= 1 << 20, !job.userData.isEmpty, !job.userData.contains(0),
      String(data: job.userData, encoding: .utf8) != nil, job.hasDeadline,
      (0...21660).contains(job.deadline.date.timeIntervalSinceNow)
    else { throw ConnectProblem.denied }
    return try await provision(profile)
  }

  func provision(_ profile: ConnectProfile, launch: Spooktacular_Server_V1alpha1_LaunchConfiguration? = nil) async throws -> Machine {
    guard profile.valid, let source = profile.source, let instance = profile.instance,
          (profile.kind == .launch) == (launch != nil) else { throw ConnectProblem.denied }
    if profile.kind == .agent {
      let reply = try await request(Request(command: .inspect, name: source))
      guard let row = reply.machines.first, row.machine.name == source,
        row.machine.instanceID == instance, row.state == "stopped",
        !row.machine.firstBoot, row.machine.ephemeral != true
      else { throw ConnectProblem.denied }
      return row.machine
    }
    let name = "job-" + UUID().uuidString.lowercased()
    var create = Request(command: .create, name: name, source: source,
      account: Account(remoteLogin: false, autoLogin: false), ephemeral: true, expectedInstance: instance)
    if launch == nil, profile.networkMode != nil { create.network = profile.approvedNetwork }
    if let launch {
      guard let offer = profile.offer, let guest = Guest(rawValue: launch.os), offer.os == launch.os,
        launch.diskBytes == offer.diskBytes, launch.vcpus > 0, launch.memoryBytes >= gib,
        launch.memoryBytes.isMultiple(of: gib), launch.userData.isEmpty || offer.allowUserData,
        launch.userData.count <= 65536, !launch.userData.contains(0),
        String(data: launch.userData, encoding: .utf8) != nil else { throw ConnectProblem.denied }
      create.network = try profile.network(for: launch)
      create.guest = guest
      create.cpus = Int(launch.vcpus)
      create.memory = launch.memoryBytes
      create.disk = launch.diskBytes
      if guest == .linux { create.account = nil }
    }
    let reply = try await request(create, seconds: 300)
    guard let row = reply.machines.first, row.state == "stopped",
      row.machine.name == name, row.machine.instanceID != nil, row.machine.ephemeral == true,
      row.machine.guest == create.guest,
      row.machine.mode == (create.network?.mode ?? .shared),
      row.machine.network?.policy == create.network?.policy,
      row.machine.network?.group == create.network?.group,
      row.machine.network?.pooled == create.network?.pooled,
      create.guest == .linux || (row.machine.user == "developer" && row.machine.firstBoot)
    else { throw ConnectProblem.invalid }
    return row.machine
  }

  func boot(_ machine: Machine, profile: ConnectProfile, job: ConnectJob? = nil,
            userData: Data = Data()) async throws {
    guard let instance = machine.instanceID, (profile.kind == .job) == (job != nil) else {
      throw ConnectProblem.invalid
    }
    var start = Request(command: .run, name: machine.name, expectedInstance: instance)
    if profile.kind != .agent && machine.guest == .macos { start.password = UUID().uuidString + UUID().uuidString }
    if !userData.isEmpty && profile.offer?.allowUserData != true { throw ConnectProblem.denied }
    if job != nil || profile.kind == .runner || !userData.isEmpty {
      let dir = jobDirectory(instance)
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false,
                                              attributes: [.posixPermissions: 0o700])
      if !userData.isEmpty {
        try userData.write(to: dir.appendingPathComponent("user-data.sh"), options: .withoutOverwriting)
      }
      if let job {
        guard job.deadline.date.timeIntervalSinceNow > 0 else { throw ConnectProblem.timeout }
        for (file, bytes) in [
          ("spook-job.sh", job.userData), ("result-url", Data(job.resultURL.utf8)),
          ("result-header", Data("Authorization: Bearer \(job.resultToken)\n".utf8)),
        ] {
          try bytes.write(to: dir.appendingPathComponent(file), options: .withoutOverwriting)
        }
      }
      start.share = dir.path
    }
    _ = try await request(start, seconds: 180)
  }

  func clearShare(_ instance: UUID) throws {
    let dir = jobDirectory(instance)
    if FileManager.default.fileExists(atPath: dir.path) { try FileManager.default.removeItem(at: dir) }
  }

  func stop(_ binding: ConnectBinding) async throws {
    _ = try await request(Request(command: .stop, name: binding.name, force: binding.disposable,
                                expectedInstance: binding.instance), seconds: 90)
  }

  func discardJob(_ binding: ConnectBinding) async throws {
    guard binding.disposable else { throw ConnectProblem.denied }
    try clearShare(binding.instance)
    guard let row = try await inventory().first(where: { $0.machine.instanceID == binding.instance })
    else { return }
    guard row.machine.name == binding.name, row.machine.ephemeral == true else { throw ConnectProblem.denied }
    if row.state == "stopped" {
      _ = try await request(Request(command: .rm, name: binding.name, force: true,
                                   expectedInstance: binding.instance), seconds: 90)
    } else {
      try await stop(binding)
    }
  }
}
