import Foundation
import Testing
@testable import SpookCore

@Suite("Async service requests and guest sampling")
struct ConcurrencyTests {
    @Test func earlyAndLateReplies() async throws {
        let early = AsyncReply()
        early.finish(.failure(Failure("disconnected")))
        do {
            _ = try await early.receive(until: .now + .seconds(5)) { Issue.record("Submitted after disconnect") }
            Issue.record("Expected disconnect")
        } catch let error as Failure {
            #expect(error.localizedDescription == "disconnected")
        }
        let reply = AsyncReply()
        let bytes = try await reply.receive(until: .now + .seconds(5)) {
            reply.finish(.success(Data([42])))
            reply.finish(.failure(Failure("late disconnect")))
        }
        #expect(bytes == Data([42]))
    }

    @Test func simultaneousCompletions() async throws {
        let reply = AsyncReply()
        let (started, signal) = AsyncStream.makeStream(of: Void.self)
        let waiter = Task {
            try await reply.receive(until: .now + .seconds(5)) { signal.finish() }
        }
        for await _ in started { break }
        await withTaskGroup(of: Void.self) { group in
            for byte in UInt8(0)..<32 {
                group.addTask { reply.finish(.success(Data([byte]))) }
            }
        }
        let bytes = try await waiter.value
        #expect(bytes.count == 1)
        #expect(try #require(bytes.first) < 32)
    }

    @Test func deadlineAndLateReply() async throws {
        let reply = AsyncReply()
        do {
            _ = try await reply.receive(until: .now + .milliseconds(50)) {}
            Issue.record("Unexpected response")
        } catch let error as Failure {
            #expect(error.localizedDescription.contains("Timed out"))
        }
        reply.finish(.success(Data()))
    }

    @Test func cancellationWhileWaiting() async throws {
        let reply = AsyncReply()
        let (started, signal) = AsyncStream.makeStream(of: Void.self)
        let task = Task {
            try await reply.receive(until: .now + .seconds(10)) {
                signal.yield(())
                signal.finish()
            }
        }
        for await _ in started { break }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        reply.finish(.success(Data()))
    }

    @Test func cancelledBeforeSubmission() async {
        let (gate, signal) = AsyncStream.makeStream(of: Void.self)
        let task = Task {
            for await _ in gate { break }
            return try await AsyncReply().receive(until: .now + .seconds(5)) {
                Issue.record("Submitted a cancelled request")
            }
        }
        task.cancel()
        signal.finish()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func asyncProtocolMismatch() async {
        var cli = CLI()
        cli.transport = { _,_ in Issue.record("Blocked on the synchronous transport"); return Response() }
        cli.asyncTransport = { request, _ in
            #expect(request.command == .ps)
            return Response(protocolVersion: 999)
        }
        await #expect(throws: Failure.self) { try await cli.perform(["stats", "--guest"]) }
    }

    private let inventory = [
        Status(machine: sample("first"), state: "running"),
        Status(machine: sample("idle"), state: "stopped"),
        Status(machine: sample("second"), state: "running"),
        Status(machine: sample("paused"), state: "paused"),
        Status(machine: sample("third"), state: "running")
    ]

    @Test func boundedSampling() async throws {
        // Hold the first two probes until both have started. Release the second
        // first and verify that the third starts while the first is still held.
        let (starts, signal) = AsyncStream.makeStream(of: String.self)
        let (first, releaseFirst) = AsyncStream.makeStream(of: Void.self)
        let (second, releaseSecond) = AsyncStream.makeStream(of: Void.self)
        let watchdog = Task {
            try await Task.sleep(for: .seconds(10))
            signal.finish()
            releaseFirst.finish()
            releaseSecond.finish()
        }
        defer { watchdog.cancel() }
        let rows = inventory
        let task = Task {
            try await GuestReading.collect(rows, includeUsage: true) { machine in
                signal.yield(machine.name)
                switch machine.name {
                case "first": for await _ in first { break }
                case "second":
                    for await _ in second { break }
                    throw Failure("private stderr")
                case "third": break
                default: Issue.record("Probed an inactive guest")
                }
                return try Usage(line: machine.name == "first" ? "1 2 3 4 5" : "9 8 7 6 5")
            }
        }
        var iterator = starts.makeAsyncIterator()
        let initial = [await iterator.next(), await iterator.next()].compactMap { $0 }
        #expect(initial.sorted() == ["first", "second"])
        releaseSecond.finish()
        #expect(await iterator.next() == "third")
        releaseFirst.finish()
        let readings = try await task.value
        #expect(readings.map(\.name) == rows.map(\.machine.name))
        #expect(readings.map { $0.usage?.cpuPercent } == [1, nil, nil, nil, 9])
        #expect(readings.filter { $0.error != nil }.map(\.name) == ["second"])
        #expect(readings[2].error?.contains("private stderr") == false)
    }

    @Test func cancelWithoutStartingMoreProbes() async {
        let rows = inventory
        let (starts, signal) = AsyncStream.makeStream(of: String.self)
        let task = Task {
            try await GuestReading.collect(rows, includeUsage: true) { machine in
                signal.yield(machine.name)
                if machine.name == "third" { Issue.record("Scheduled after cancellation") }
                try await Task.sleep(for: .seconds(10))
                return try Usage(line: "1 2 3 4 5")
            }
        }
        for await _ in starts { break }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func capturedMetricsHaveSeparateDiagnostics() async throws {
        let result = try await Remote.run(sample(), executable: "/bin/sh",
                                          args: ["-c", "echo diagnostic >&2; echo '1 2 3 4 5'"],
                                          timeout: 5, output: .metrics)
        #expect(result.stdout == "1 2 3 4 5\n")
        #expect(result.exitCode == 0)
    }

    @Test func noProbesForHostOnlyOrEmptySamples() async throws {
        for rows in [inventory, []] {
            let readings = try await GuestReading.collect(rows, includeUsage: rows.isEmpty) { _ in
                Issue.record("Unexpected probe")
                throw Failure("Unexpected probe")
            }
            #expect(readings.map(\.name) == rows.map(\.machine.name))
            #expect(readings.allSatisfy { $0.usage == nil && $0.error == nil })
        }
    }
}
