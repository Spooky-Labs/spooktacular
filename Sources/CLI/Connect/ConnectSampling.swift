import Dispatch
import Foundation
import Synchronization

// One schedule per stream. Only the consumer collects snapshots, even if a
// command and several system notifications arrive during a slow inventory.
final class ConnectSampling: Sendable {
  struct Schedule {
    private var interval: Int?
    private var previous: DispatchTime?
    private var pending = false

    mutating func update(_ seconds: UInt32) -> Bool {
      let value = max(1, min(10, Int(seconds)))
      guard value != interval else { return false }
      interval = value
      return true
    }

    mutating func request() -> Bool {
      guard !pending else { return false }
      pending = true
      return true
    }

    // A shorter interval takes effect relative to the last sample. Duplicate
    // settings and bursts of changes never push a deadline out or cause a flood.
    mutating func next(at now: DispatchTime) -> DispatchTime {
      guard let interval else { return .distantFuture }
      if let previous {
        let due = previous + .seconds(pending ? 1 : interval)
        if due > now { return due }
      }
      previous = now
      pending = false
      return now
    }
  }

  private let schedule = Mutex(Schedule())
  private let wake = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))

  func update(_ seconds: UInt32) {
    if schedule.withLock({ $0.update(seconds) }) { wake.continuation.yield() }
  }

  func request() {
    if schedule.withLock({ $0.request() }) { wake.continuation.yield() }
  }

  func finish() { wake.continuation.finish() }

  func run(report: () async throws -> Void) async throws {
    let timer = DispatchSource.makeTimerSource()
    timer.setEventHandler { [wake] in wake.continuation.yield() }
    timer.activate()
    defer { timer.cancel() }
    // ProcessInfo requires an initial read before subscribing.
    _ = ProcessInfo.processInfo.thermalState
    let observer = NotificationCenter.default.addObserver(
      forName: ProcessInfo.thermalStateDidChangeNotification, object: ProcessInfo.processInfo, queue: nil
    ) { [weak self] _ in self?.request() }
    defer { NotificationCenter.default.removeObserver(observer) }

    for await _ in wake.stream {
      try Task.checkCancellation()
      let now = DispatchTime.now()
      let next = schedule.withLock { $0.next(at: now) }
      if next == now {
        try await report()
        wake.continuation.yield()
      } else {
        timer.schedule(deadline: next)
      }
    }
  }
}
