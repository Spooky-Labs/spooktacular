import CryptoKit
import Foundation
import SwiftProtobuf

struct ConnectBinding: Codable {
  let name, profile: String
  let generation: UInt64
  let instance: UUID
  let disposable: Bool
  let digest: Data?
  var deadline: Date?
}
struct ConnectJournal: Codable {
  static let startLimit = 100_000
  // A full journal must still admit a drain and stops for the host's guests.
  static let controlReserve = 1_024
  static func canAdmit(_ command: ConnectCommand, count: Int) -> Bool {
    switch command.operation {
    case .stop, .setDrain: count < startLimit + controlReserve
    default: count < startLimit
    }
  }

  var drained = false
  var commandSession: String?
  var retired: Set<String>?
  var work: [String: ConnectBinding] = [:]
  var commands: [String: Entry] = [:]
  struct Entry: Codable {
    let digest: Data
    var response: Data
  }

  mutating func begin(_ session: String) {
    // Server issues a fresh ID for every stream. Old commands fail the session
    // check before lookup. Keep legacy journals through the first session,
    // along with all uncertain outcomes, active bindings and retired IDs.
    if let commandSession, commandSession != session {
      commands = commands.filter { id, entry in
        guard let saved = try? ConnectOutcome(serializedBytes: entry.response),
          saved.commandID == id else { return true }
        return saved.stage != .completed && saved.stage != .rejected
      }
    }
    commandSession = session
  }
}

actor ConnectController {
  let runtime: ConnectRuntime
  let profiles: [String: ConnectProfile]
  let sharing: InventorySharing
  private var cloud: EC2Report?
  private var resources = HostResources()
  private var io = HostIO()
  func updateCloud(_ value: EC2Report?) { cloud = value }
  private var state: ConnectJournal
  private let file: URL
  private var busy = Set<String>()
  private var session = ""
  private var tunnels = Set<String>()

  func reserveService(_ open: ServiceInvitation) async throws -> UInt16 {
    guard !session.isEmpty, open.sessionID == session, sharing.network == true, !draining,
          tunnels.count < 16, open.ticket.wholeMatch(of: #/[a-f0-9]{32}/#) != nil,
          let binding = state.work[open.workload], binding.instance.uuidString == open.instance,
          let profile = profiles[binding.profile], profile.kind == .launch,
          binding.digest == (try profile.digest), let policy = profile.networkPolicy,
          let service = policy.services?.first(where: { $0.name == open.service && $0.tunnel == true }),
          profile.valid, tunnels.insert(open.ticket).inserted else { throw ConnectProblem.denied }
    do {
      let rows = try await runtime.inventory()
      try Task.checkCancellation()
      guard session == open.sessionID, !draining, state.work[open.workload]?.instance == binding.instance,
            let row = rows.first(where: { $0.machine.instanceID == binding.instance }),
            row.state == "running", row.networkState == "attached",
            row.machine.network == profile.approvedNetwork,
            row.traffic?.listening.contains(service.name) == true else { throw ConnectProblem.denied }
      return service.hostPort
    } catch {
      tunnels.remove(open.ticket)
      throw error
    }
  }

  func releaseService(_ ticket: String) { tunnels.remove(ticket) }
  private var sequence: UInt64 = 0
  private var draining: Bool {
    state.drained
      || FileManager.default.fileExists(atPath: runtime.root.appendingPathComponent("drain").path)
  }

  init(runtime: ConnectRuntime, profiles: [String: ConnectProfile]) throws {
    self.runtime = runtime
    sharing = .read(runtime.root)
    self.profiles = profiles
    file = runtime.root.appendingPathComponent("state.json")
    state =
      FileManager.default.fileExists(atPath: file.path)
      ? try JSONDecoder().decode(ConnectJournal.self, from: Data(contentsOf: file)) : ConnectJournal()
  }
  func begin(_ id: String, sampling: ConnectSampling? = nil) throws {
    guard !id.isEmpty else { throw ConnectProblem.invalid }
    // Inventory-only connections need no journal write on welcome.
    let needsCheckpoint = !state.commands.isEmpty && state.commandSession != id
    state.begin(id)
    if needsCheckpoint { try persist() }
    session = id
    sequence = 0
    resources.resetCPU()
    resources.observePressure(sampling)
    io = HostIO()
  }
  func end() {
    session = ""
    resources.observePressure(nil)
  }
  private func persist() throws {
    try JSONEncoder().encode(state).write(to: file, options: .atomic)
  }
  func snapshot() async throws -> ConnectRequest {
    let prior = state.work
    let rows = try await runtime.inventory()
    for (id, binding) in prior where state.work[id]?.instance == binding.instance && binding.disposable && !busy.contains(id) &&
      !rows.contains(where: { $0.machine.instanceID == binding.instance }) {
      try runtime.clearShare(binding.instance)
      retire(id)
      try persist()
    }
    sequence += 1
    var request = ConnectRequest()
    request.snapshot.metrics = sharing.report(cloud: cloud)
    var activity = io.sample(network: sharing.network == true)
    resources.sample(into: &activity)
    request.snapshot.metrics.activity = activity
    request.snapshot.sequence = sequence
    request.snapshot.observedAt = .init(date: Date())
    let unavailable = draining || state.commands.count >= ConnectJournal.startLimit
    request.snapshot.draining = unavailable
    let count = rows.filter {
      $0.machine.guest == .macos && $0.isActive
    }.count
    request.snapshot.freeMacosSlots = unavailable ? 0 : UInt32(max(0, 2 - count))
    request.snapshot.freeDiskBytes = (try? await runtime.service().volumeFree) ?? 0
    request.snapshot.guests = rows.map { row in
      .with { guest in
        let m = row.machine
        guest.instanceID = m.instanceID?.uuidString ?? ""
        guest.os = m.guest.rawValue
        guest.name = m.name
        guest.diskBytes = m.disk
        guest.sourceTemplate = m.template ?? ""
        guest.disposable = m.ephemeral == true
        guest.dedicatedStorage = row.storageUUID != nil
        if let date = row.startedAt { guest.started = Int64(date.timeIntervalSince1970) }
        if sharing.network == true {
          guest.networkMode = m.mode.rawValue
          if let management = m.management {
            guest.managementIp = management.ip
            guest.managementMac = management.mac
          }
          guest.networkState = row.networkState ?? ""
          if let name = m.network?.policy?.name { guest.networkPolicy = name }
          if let name = m.network?.group { guest.networkGroup = name }
          if let traffic = row.traffic {
            guest.networkSentBytes = traffic.sent
            guest.networkReceivedBytes = traffic.received
            guest.networkDeniedPackets = traffic.denied
            guest.networkIoErrors = traffic.errors
            guest.listeningServices = traffic.listening
          }
          guest.reservedIp = m.ip ?? ""
          guest.mac = m.mode == .none ? "" : m.mac
          guest.subnet = m.cidr ?? ""
        }
        guest.state = row.state
        guest.vcpus = UInt32(clamping: m.cpus)
        guest.memoryBytes = m.memory
        if let (id, b) = state.work.first(where: {
          $0.value.instance == m.instanceID && $0.value.name == m.name
        }) {
          guest.workloadID = id
          guest.generation = b.generation
          guest.profileID = b.profile
          if sharing.network == true, let profile = profiles[b.profile], profile.kind == .launch,
            profile.approvedNetwork == m.network, b.digest == (try? profile.digest) {
            guest.tunnelServices = (profile.networkPolicy?.services ?? []).filter {
              $0.tunnel == true && guest.listeningServices.contains($0.name)
            }.map(\.name)
          }
        }
      }
    }
    return request
  }

  func handle(_ c: ConnectCommand, output: ConnectOutput, fetch: @escaping ConnectDeliver) async {
    var result = ConnectOutcome()
    result.commandID = c.commandID
    result.stage = .rejected
    result.reasonCode = "policy"
    guard !Task.isCancelled, !session.isEmpty, c.sessionID == session, c.commandID.count == 32,
      c.acceptBefore.date.timeIntervalSinceNow > 0, c.acceptBefore.date.timeIntervalSinceNow <= 60,
      let bytes = try? c.serializedData()
    else {
      output.emit(result)
      return
    }
    let digest = Data(SHA256.hash(data: bytes))
    if let saved = state.commands[c.commandID] {
      if digest == saved.digest, let previous = try? ConnectOutcome(serializedBytes: saved.response) {
        output.emit(previous)
      } else {
        output.emit(result)
      }
      return
    }
    guard ConnectJournal.canAdmit(c, count: state.commands.count) else {
      result.reasonCode = "journal_full"
      output.emit(result)
      return
    }
    guard busy.count < (c.start.hasLaunch ? 16 : 4) else {
      output.emit(result)
      return
    }
    let id = c.start.workloadID.isEmpty ? c.stop.workloadID : c.start.workloadID
    guard !busy.contains(id) else {
      output.emit(result)
      return
    }
    busy.insert(id)
    defer { busy.remove(id) }
    do {
      result.stage = .accepted
      result.reasonCode = ""
      state.commands[c.commandID] = .init(digest: digest, response: try result.serializedData())
      try persist()
      output.emit(result)
      switch c.operation {
      case .setDrain(let d): state.drained = d.enabled
      case .stop(let stop):
        guard let b = state.work[id], b.generation == stop.generation,
          b.instance.uuidString == stop.expectedInstanceID,
          let approved = profiles[b.profile], let digest = b.digest, try approved.digest == digest
        else { throw ConnectProblem.denied }
        if b.disposable {
          try await runtime.discardJob(b)
          retire(id)
        } else {
          try await runtime.stop(b)
        }
        result.instanceID = b.instance.uuidString
      case .start(let start):
        guard !draining, id.wholeMatch(of: #/[a-z][a-z0-9-]{0,62}/#) != nil,
          state.work[id] == nil, state.retired?.contains(id) != true, start.generation == 1,
          let profile = profiles[start.profileID], profile.valid,
          start.hasLaunch == (profile.kind == .launch),
          start.hasJob == (profile.kind == .job), try profile.digest == start.profileSha256
        else { throw ConnectProblem.denied }
        let machine: Machine
        if start.hasJob {
          machine = try await runtime.cloneJob(profile, id: id, job: start.job)
        } else {
          machine = try await runtime.provision(profile, launch: start.hasLaunch ? start.launch : nil)
        }
        guard let instance = machine.instanceID else { throw ConnectProblem.invalid }
        if profile.kind == .agent {
          let prior = state.work.filter { $0.value.instance == instance }.keys
          state.retired = (state.retired ?? []).union(prior)
          state.work = state.work.filter { $0.value.instance != instance }
        }
        let binding = ConnectBinding(
          name: machine.name, profile: start.profileID, generation: start.generation,
          instance: instance, disposable: profile.kind != .agent, digest: start.profileSha256,
          deadline: start.hasJob ? start.job.deadline.date : (profile.kind == .runner ? Date().addingTimeInterval(21600) : nil))
        state.work[id] = binding
        result.instanceID = instance.uuidString
        do {
          try persist()
          guard session == c.sessionID, !draining else { throw ConnectProblem.denied }
          try await runtime.boot(machine, profile: profile, job: start.hasJob ? start.job : nil,
                                 userData: start.hasLaunch ? start.launch.userData : Data())
        } catch {
          if binding.disposable { await discardOrScheduleCleanup(id, binding) }
          throw error
        }
      case nil: throw ConnectProblem.denied
      }
      result.stage = .completed
    } catch ConnectProblem.denied {
      result.stage = .rejected
      result.reasonCode = "policy"
    } catch {
      result.stage = .failed
      result.reasonCode = "local_failure"
    }
    do {
      state.commands[c.commandID] = .init(digest: digest, response: try result.serializedData())
      try persist()
      output.emit(result)
      if result.stage == .completed, case .start(let start) = c.operation,
        profiles[start.profileID]?.kind == .runner, let binding = state.work[id] {
        await runner(c, binding, fetch)
      }
    } catch { output.finish() }
  }

  private func retire(_ id: String) {
    state.work.removeValue(forKey: id)
    state.retired = (state.retired ?? []).union([id])
  }

  // A cancelled stream cannot issue new XPC requests. Leave the binding for
  // the independent reaper, including across restart, if immediate cleanup fails.
  private func discardOrScheduleCleanup(_ id: String, _ binding: ConnectBinding) async {
    do {
      try await runtime.discardJob(binding)
      retire(id)
    } catch {
      state.work[id]?.deadline = .distantPast
    }
  }

  // Enforce the deadline locally even across a stream outage or CLI restart.
  func reapJobs() async {
    for (id, b) in state.work {
      guard !Task.isCancelled else { return }
      guard let deadline = b.deadline, deadline.timeIntervalSinceNow <= 0, !busy.contains(id),
        state.work[id]?.instance == b.instance,
        let profile = profiles[b.profile], b.disposable, let digest = b.digest,
        (try? profile.digest) == digest else { continue }
      busy.insert(id)
      defer { busy.remove(id) }
      do {
        try await runtime.discardJob(b)
        retire(id)
        try persist()
      } catch { FileHandle.standardError.write(Data("Job cleanup pending.\n".utf8)) }
    }
  }

  // The guest reads its one-use HTTPS ticket from the read-only share.
  // Keep the credential out of argv, the command journal and the template.
  private func runner(_ command: ConnectCommand, _ binding: ConnectBinding, _ fetch: ConnectDeliver) async {
    let id = command.start.workloadID
    do {
      try Task.checkCancellation()
      guard session == command.sessionID, !draining else { throw ConnectProblem.denied }
      let ticket = try await fetch(.with {
        $0.guestRedemption = true
        $0.sessionID = command.sessionID
        $0.workloadID = id
        $0.generation = binding.generation
        $0.instanceID = binding.instance.uuidString
      })
      try Task.checkCancellation()
      guard session == command.sessionID, !draining, let origin = profiles[binding.profile]?.resultOrigin,
        ticket.wholeMatch(of: #/[0-9a-f]{64}/#) != nil else { throw ConnectProblem.denied }
      let share = runtime.jobDirectory(binding.instance)
      try Data(("Authorization: Bearer " + ticket + "\n").utf8).write(
        to: share.appendingPathComponent("runner-header"), options: .atomic)
      try Data((origin + "/v1/runners/" + id).utf8).write(
        to: share.appendingPathComponent("runner-url"), options: .atomic)
    } catch {
      FileHandle.standardError.write(Data("Runner configuration unavailable. Check the assignment.\n".utf8))
      await discardOrScheduleCleanup(id, binding)
      do { try persist() } catch { FileHandle.standardError.write(Data("Could not save runner cleanup state.\n".utf8)) }
    }
  }
}
