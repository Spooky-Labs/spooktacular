import Foundation
import Logging

// Only allowlisted metadata enters the log. Never record argv, transport payloads or error text.
/// Maintains the bounded event journal and live progress reports for daemon jobs.
@MainActor
final class Activity {
    /// The location of the persisted lifecycle journal.
    let journal: URL
    /// The structured logger for operation metadata.
    let logger = Logger(label: "com.spooktacular.app.daemon")
    /// The most recent lifecycle events in chronological order.
    private(set) var events: [VMEvent]
    private var jobs = [UUID: JobProgress]()
    /// A task-local reporting callback inherited by work for the current operation.
    @TaskLocal nonisolated static var current: (@Sendable (JobProgress) -> Void)?

    /// Loads the saved event history from the service home if it can be decoded.
    init(root: URL) {
        journal = root.appendingPathComponent("events.json")
        events = (try? JSONDecoder().decode([VMEvent].self, from: Data(contentsOf: journal))) ?? []
    }

    /// Records an operation and keeps at most 1,000 recent events.
    ///
    /// Pass only action and outcome labels. Never pass credentials, raw arguments, or error descriptions.
    func record(_ name: String, _ action: String, _ outcome: String) {
        let event = VMEvent(machine: validIdentifier(name) ? name : "", action: action, outcome: outcome)
        events.append(event)
        if events.count > 1000 { events.removeFirst(events.count - 1000) }
        logger.info("VM operation", metadata: ["vm": .string(event.machine), "action": .string(action), "result": .string(outcome)])
        do { try JSONEncoder().encode(events).write(to: journal, options: .atomic) }
        catch { logger.warning("Could not persist event history") }
    }

    /// Looks up the latest progress for an active operation, or returns nil for unknown jobs.
    func progress(_ id: UUID?) -> JobProgress? { id.flatMap { jobs[$0] } }

    /// Tracks a command's progress for the duration of its work.
    ///
    /// - Returns: The result of the supplied operation.
    /// - Throws: The original operation error after recording a failed event.
    func perform(_ request: Request, work: nonisolated(nonsending) () async throws -> Response) async throws -> Response {
        let action = request.command.rawValue
        let name = request.name
        record(name, action, "requested")
        let id = request.operation ?? UUID()
        jobs[id] = JobProgress(stage: "Preparing")
        defer { jobs[id] = nil }
        do {
            let result = try await Self.$current.withValue({ [weak self] value in
                Task { @MainActor in
                    guard let self, self.jobs[id] != nil else { return }
                    self.jobs[id] = value
                }
            }, operation: work)
            // Only the guest delegate can confirm a graceful shutdown.
            let pendingShutdown = request.command == .stop && !request.force
            record(name, action, pendingShutdown ? "submitted" : "completed")
            return result
        } catch {
            record(name, action, "failed")
            throw error
        }
    }
}

/// Adapts URL session download progress to a daemon job report.
final class DownloadProgress: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    /// The job callback captured for this download.
    let report = Activity.current
    /// The time used to estimate average transfer speed.
    let started = Date()
    /// Leaves the downloaded file for the session's async completion handler.
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {}
    /// Publishes byte counts and estimated throughput for a restore image transfer.
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten bytes: Int64, totalBytesExpectedToWrite total: Int64) {
        report?(JobProgress(stage: "Downloading macOS", completed: bytes, total: total,
                            bytesPerSecond: Double(bytes) / max(0.1, -started.timeIntervalSinceNow)))
    }
}
