import Foundation
import Testing
@testable import SpookCore

@Suite("Async service requests", .tags(.concurrency), .timeLimit(.minutes(1)))
struct ConcurrencyTests {
    @Test func earlyAndLateReplies() async throws {
        let early = AsyncReply()
        early.finish(.failure(Failure("disconnected")))
        let error = try await #require(throws: Failure.self) {
            try await early.receive(until: .now + .seconds(5)) { Issue.record("Submitted after disconnect") }
        }
        #expect(error.localizedDescription == "disconnected")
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
        let error = try await #require(throws: Failure.self) {
            try await reply.receive(until: .now + .milliseconds(50)) {}
        }
        #expect(error.localizedDescription.contains("Timed out"))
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

    @Test("CLI rejects incompatible replies", arguments: incompatibleProtocolVersions, ["ps", "stats"])
    func incompatibleReply(version: Int?, command: String) async throws {
        var cli = testCLI()
        cli.output = { _ in Issue.record("Printed an incompatible reply") }
        // Leave the other transport wired to the fixture's unexpected-call failure.
        if command == "ps" {
            cli.transport = { request, _, _ in
                #expect(request.command == .ps)
                return Response(protocolVersion: version)
            }
        } else {
            cli.asyncTransport = { request, _ in
                #expect(request.command == .ps)
                return Response(protocolVersion: version)
            }
        }
        let error = try await #require(throws: Failure.self) { try await cli.perform([command]) }
        #expect(error.localizedDescription.contains("Update the CLI and daemon together"))
    }
}
