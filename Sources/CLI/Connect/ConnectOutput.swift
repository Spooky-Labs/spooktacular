import SwiftProtobuf

// The single gRPC writer consumes messages in order. Each admitted command
// reserves space for acceptance, its final result and a release marker. The
// sampler has its own slot and waits for the write before collecting again.
struct ConnectOutput: Sendable {
  private enum Event: Sendable {
    case send(ConnectRequest)
    case release
  }

  static let commandLimit = 16
  private let events = AsyncStream<Event>.makeStream(bufferingPolicy: .bufferingOldest(3 * commandLimit + 1))
  private let slots = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingOldest(commandLimit))
  private let written = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingOldest(1))
  let sampling = ConnectSampling()

  init() {
    for _ in 0..<Self.commandLimit { slots.continuation.yield() }
  }

  func finish() {
    sampling.finish()
    slots.continuation.finish()
    written.continuation.finish()
    events.continuation.finish()
  }

  func write(_ send: (ConnectRequest) async throws -> Void) async throws {
    defer { finish() }
    for await event in events.stream {
      try Task.checkCancellation()
      switch event {
      case .send(let message):
        try await send(message)
        if case .snapshot = message.event { written.continuation.yield() }
      case .release:
        slots.continuation.yield()
      }
    }
  }

  func reserveCommand() async throws {
    var available = slots.stream.makeAsyncIterator()
    guard await available.next() != nil else { throw ConnectProblem.invalid }
    try Task.checkCancellation()
  }

  func releaseCommand() { enqueue(.release) }

  func emit(_ result: ConnectOutcome) {
    enqueue(.send(.with { $0.result = result }))
    if result.stage != .accepted { sampling.request() }
  }

  func report(_ message: ConnectRequest) async throws {
    enqueue(.send(message))
    var ack = written.stream.makeAsyncIterator()
    guard await ack.next() != nil else { throw ConnectProblem.invalid }
    try Task.checkCancellation()
  }

  private func enqueue(_ event: Event) {
    if case .dropped = events.continuation.yield(event) { finish() }
  }
}
