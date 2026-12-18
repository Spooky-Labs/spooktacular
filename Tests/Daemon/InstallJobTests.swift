import Foundation
import Synchronization
import Testing
@testable import SpookCore

@Suite("Unpublished guest installation", .tags(.concurrency), .timeLimit(.minutes(1)))
@MainActor
struct InstallJobTests {
    @Test func cancellationWaitsForCleanupAndAllowsRetry() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let (starts, signal) = AsyncStream.makeStream(of: Void.self)
        var requests = 0
        let manager = try Manager(root: root, fetchImage: { _ in
            requests += 1
            signal.yield()
            try await Task.sleep(for: .seconds(5))
            throw Failure("Unexpected timeout")
        }, checkSpace: { _ in 4 * gib })
        let cancel = Request(command: .installCancel, name: "build")
        await #expect(throws: Failure.self) { try await manager.handle(cancel, image: nil) }
        var iterator = starts.makeAsyncIterator()
        for _ in 1...2 {
            let create = Task {
                defer { signal.yield() }
                return try await manager.handle(Request(command: .create, name: "build"), image: nil)
            }
            _ = await iterator.next()
            await #expect(throws: Failure.self) {
                try await manager.handle(Request(command: .installCancel, name: "other"), image: nil)
            }
            await #expect(throws: Failure.self) {
                try await manager.handle(Request(command: .create, name: "other"), image: nil)
            }
            let reply = try await manager.handle(cancel, image: nil)
            #expect(reply.message.contains("Cancellation requested"))
            do {
                _ = try await create.value
                Issue.record("Cancelled install published")
            } catch {
                #expect(error.localizedDescription.contains("cancelled by operator"))
            }
            _ = await iterator.next()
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
        do {
            _ = try await manager.handle(Request(command: .create, name: "build"), image: nil)
            Issue.record("Installation should fail")
        } catch {
            #expect(error.localizedDescription.contains("1 GiB"))
            #expect(error.localizedDescription.contains("images"))
        }
    }

    @Test(.tags(.storage), arguments: [gib - 1, gib])
    func lowSpaceDuringInstallStopsAndJoinsWorker(_ remaining: UInt64) async throws {
        let free = Mutex<UInt64>(4 * gib)
        let job = InstallJob(paths: [URL(fileURLWithPath: "/")], interval: .milliseconds(5)) { _ in
            free.withLock { $0 }
        }
        var unwound = false
        do {
            _ = try await job.run {
                defer { unwound = true }
                free.withLock { $0 = remaining }
                try await Task.sleep(for: .seconds(2))
                Issue.record("Low space did not cancel the worker")
                return Response()
            }
            Issue.record("Published despite low space")
        } catch {
            #expect(error.localizedDescription.contains("1 GiB"))
        }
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
