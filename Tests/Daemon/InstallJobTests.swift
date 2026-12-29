import Foundation
import Synchronization
import Testing
@testable import SpookCore

@Suite("Unpublished guest installation", .tags(.concurrency), .timeLimit(.minutes(1)))
@MainActor
struct InstallJobTests {
    private enum Event { case downloading, finished }

    /// Suspend the mock worker until the job cancels it, even on a busy test runner.
    private func waitForCancellation() async throws -> Never {
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        defer { continuation.finish() }
        var iterator = stream.makeAsyncIterator()
        _ = await iterator.next()
        try Task.checkCancellation()
        throw Failure("Worker resumed without cancellation")
    }

    @Test func cancellationWaitsForCleanupAndAllowsRetry() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let (starts, signal) = AsyncStream.makeStream(of: Event.self)
        var requests = 0
        let manager = try Manager(root: root, fetchImage: { _ in
            requests += 1
            signal.yield(.downloading)
            try await waitForCancellation()
        }, checkSpace: { _ in 4 * gib })
        let cancel = Request(command: .installCancel, name: "build")
        await #expect(throws: Failure.self) { try await manager.handle(cancel, image: nil) }
        var iterator = starts.makeAsyncIterator()
        for _ in 1...2 {
            let create = Task {
                defer { signal.yield(.finished) }
                return try await manager.handle(Request(command: .create, name: "build"), image: nil)
            }
            defer { create.cancel() }
            try #require(await iterator.next() == .downloading)
            await #expect(throws: Failure.self) {
                try await manager.handle(Request(command: .installCancel, name: "other"), image: nil)
            }
            await #expect(throws: Failure.self) {
                try await manager.handle(Request(command: .create, name: "other"), image: nil)
            }
            let info = try await manager.handle(Request(command: .info), image: nil)
            let blockers = try #require(info.upgradeBlockers)
            #expect(blockers.contains { $0.contains("image download") })
            #expect(blockers.contains { $0.contains("installation of build") })
            let reply = try await manager.handle(cancel, image: nil)
            #expect(reply.message.contains("Cancellation requested"))
            let failure = try await #require(throws: Failure.self) { try await create.value }
            #expect(failure.localizedDescription.contains("cancelled by operator"))
            #expect(await iterator.next() == .finished)
            #expect(try await manager.handle(Request(command: .info), image: nil).upgradeBlockers == [])
            #expect(try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("machines").path).isEmpty)
            #expect(try await manager.handle(Request(command: .ps), image: nil).machines.isEmpty)
        }
        #expect(requests == 2)
    }

    @Test func insufficientCacheSpacePreventsDownload() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = try Manager(root: root, fetchImage: { _ in
            Issue.record("Started download with no space")
            throw Failure("Unexpected download")
        }, checkSpace: { $0.lastPathComponent == "images" ? gib : 4 * gib })
        let failure = try await #require(throws: Failure.self) {
            try await manager.handle(Request(command: .create, name: "build"), image: nil)
        }
        #expect(failure.localizedDescription.contains("1 GiB"))
        #expect(failure.localizedDescription.contains("images"))
    }

    @Test(.tags(.storage), arguments: [gib - 1, gib])
    func lowSpaceDuringInstallStopsAndJoinsWorker(_ remaining: UInt64) async throws {
        let free = Mutex<UInt64>(4 * gib)
        let job = InstallJob(paths: [URL(fileURLWithPath: "/")], interval: .milliseconds(5)) { _ in
            free.withLock { $0 }
        }
        var unwound = false
        let failure = try await #require(throws: Failure.self) {
            try await job.run {
                defer { unwound = true }
                free.withLock { $0 = remaining }
                try await waitForCancellation()
            }
        }
        #expect(failure.localizedDescription.contains("1 GiB"))
        #expect(unwound)
        #expect(!job.cancel())
    }

    @Test(.tags(.storage)) func completedJobJustAboveSpaceLimitCannotBeCancelled() async throws {
        let job = InstallJob(paths: [URL(fileURLWithPath: "/")]) { _ in gib + 1 }
        let response = try await job.run { Response(message: "published") }
        #expect(response.message == "published")
        #expect(!job.cancel())
    }
}
