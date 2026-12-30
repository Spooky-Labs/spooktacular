import Dispatch
import Foundation
import SwiftProtobuf
import Testing
@testable import SpookCore

@Suite("Inventory sampling", .tags(.concurrency), .timeLimit(.minutes(1)))
struct ConnectSamplingTests {
  typealias Reply = ConnectService.Method.Connect.Output

  @Test func boundsAndLiveChangesUseTheLastSample() {
    var schedule = ConnectSampling.Schedule()
    let start = DispatchTime.now()
    #expect(schedule.next(at: start) == .distantFuture)
    #expect(schedule.update(.max) == true)
    #expect(schedule.next(at: start) == start)
    #expect(schedule.next(at: start) == start + .seconds(10))
    #expect(schedule.update(10) == false)
    #expect(schedule.update(1) == true)
    #expect(schedule.next(at: start + .milliseconds(400)) == start + .seconds(1))
    #expect(schedule.update(0) == false)
    let tick = start + .seconds(1)
    #expect(schedule.next(at: tick) == tick)
    #expect(schedule.update(5) == true)
    #expect(schedule.next(at: tick) == tick + .seconds(5))
    let late = tick + .seconds(8)
    #expect(schedule.next(at: late) == late)
    #expect(schedule.next(at: late) == late + .seconds(5))
  }

  @Test func changesCoalesceAtOneSecondAndPreserveTheInterval() {
    var schedule = ConnectSampling.Schedule()
    let start = DispatchTime.now()
    #expect(schedule.update(10) == true)
    #expect(schedule.next(at: start) == start)
    #expect(schedule.request() == true)
    #expect(schedule.request() == false)
    #expect(schedule.next(at: start) == start + .seconds(1))
    let due = start + .seconds(1)
    #expect(schedule.next(at: due) == due)
    #expect(schedule.next(at: due) == due + .seconds(10))
    #expect(schedule.request() == true)
    let later = due + .seconds(3)
    #expect(schedule.next(at: later) == later)
  }

  @Test func stalledWriterPreservesEveryCommandResult() async throws {
    let output = ConnectOutput()
    // Hold all command slots before the writer starts. A snapshot still fits.
    for index in 0..<ConnectOutput.commandLimit {
      try await output.reserveCommand()
      output.emit(.with { $0.commandID = String(index); $0.stage = .accepted })
      output.emit(.with { $0.commandID = String(index); $0.stage = .completed })
      output.releaseCommand()
    }
    async let sample: Void = output.report(.with { $0.snapshot.sequence = 1 })
    var results = [ConnectOutcome]()
    try await output.write { request in
      if case .snapshot = request.event {
        #expect(request.snapshot.sequence == 1)
        try await output.reserveCommand()
        output.emit(.with { $0.commandID = "last"; $0.stage = .rejected })
        output.releaseCommand()
      } else {
        results.append(request.result)
        if request.result.commandID == "last" { output.finish() }
      }
    }
    try await sample
    #expect(results.count == ConnectOutput.commandLimit * 2 + 1)
    #expect(results.last?.stage == .rejected)
    for index in 0..<ConnectOutput.commandLimit {
      let stages = results.filter { $0.commandID == String(index) }.map(\.stage)
      #expect(stages == [.accepted, .completed])
    }
  }

  @Test func samplingRequiresWelcome() async throws {
    let runtime = ConnectRuntime(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    let control = try ConnectController(runtime: runtime, profiles: [:])
    let connection = ServerConnection(endpoint: "https://localhost", runtime: runtime)
    let (messages, input) = AsyncStream<Reply>.makeStream()
    input.yield(.with { $0.sampling.intervalSeconds = 1 })
    input.finish()
    await #expect(throws: ConnectProblem.invalid) {
      try await connection.session(messages, control: control, output: ConnectOutput()) { _ in
        throw ConnectProblem.denied
      }
    }
  }

  @Test func disconnectCancelsPendingInventory() async throws {
    try await confirmation("The outstanding daemon request was cancelled exactly once") { cancelled in
      let (messages, input) = AsyncStream<Reply>.makeStream()
      let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      let runtime = ConnectRuntime(root: root) { request, _ in
        #expect(request.command == .ps)
        input.finish()
        do {
          try await Task.sleep(for: .seconds(5))
        } catch is CancellationError {
          cancelled()
          throw CancellationError()
        }
        Issue.record("Inventory outlived the server stream")
        return Response()
      }
      let control = try ConnectController(runtime: runtime, profiles: [:])
      let connection = ServerConnection(endpoint: "https://localhost", runtime: runtime)
      input.yield(.with { $0.welcome.sessionID = "closing"; $0.welcome.snapshotIntervalSeconds = 1 })
      try await connection.session(messages, control: control, output: ConnectOutput()) { _ in
        throw ConnectProblem.denied
      }
    }
  }

  @Test func liveUpdatesAndCommandCompletionWakeTheSampler() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    let runtime = ConnectRuntime(root: root) { _, _ in Response() }
    let control = try ConnectController(runtime: runtime, profiles: [:])
    let connection = ServerConnection(endpoint: "https://localhost", runtime: runtime)

    for id in ["initial", "reconnected"] {
      let output = ConnectOutput()
      let (messages, input) = AsyncStream<Reply>.makeStream()
      input.yield(.with { $0.welcome.sessionID = id; $0.welcome.snapshotIntervalSeconds = 10 })
      async let session: Void = connection.session(messages, control: control, output: output) { _ in
        throw ConnectProblem.denied
      }
      var reports = [UInt64]()
      var results = [ConnectOutcome]()
      var last: ContinuousClock.Instant?
      try await output.write { request in
        switch request.event {
        case .snapshot(let snapshot):
          let now = ContinuousClock.now
          if let last { #expect(now - last < .seconds(7)) }
          last = now
          reports.append(snapshot.sequence)
          switch snapshot.sequence {
          case 1:
            #expect(!snapshot.metrics.activity.hasCpuUserPercent)
            #expect(!snapshot.metrics.activity.hasIntervalSeconds)
            if id == "reconnected" { input.finish(); return }
            input.yield(.with { $0.sampling.intervalSeconds = 1 })
          case 2:
            input.yield(.with { $0.sampling.intervalSeconds = 10 })
            input.yield(.with {
              $0.command.sessionID = id
              $0.command.commandID = String(repeating: "a", count: 32)
              $0.command.acceptBefore = .init(date: Date().addingTimeInterval(30))
              $0.command.setDrain.enabled = true
            })
          default:
            #expect(snapshot.draining)
            input.finish()
          }
        case .result(let result): results.append(result)
        default: Issue.record("Unexpected request")
        }
      }
      try await session
      #expect(reports == (id == "initial" ? [1, 2, 3] : [1]))
      if id == "initial" { #expect(results.map(\.stage) == [.accepted, .completed]) }
    }
  }
}
