import Foundation
import Logging

// Only allowlisted metadata enters the log. Never record argv, transport payloads or error text.
@MainActor
final class Activity {
    let journal: URL
    let logger = Logger(label: "com.spooktacular.app.daemon")
    private(set) var events: [VMEvent]
    private var jobs = [UUID: JobProgress]()
    @TaskLocal nonisolated static var current: (@Sendable (JobProgress) -> Void)?

    init(root: URL) {
        journal = root.appendingPathComponent("events.json")
        events = (try? JSONDecoder().decode([VMEvent].self, from: Data(contentsOf: journal))) ?? []
    }

    func record(_ name: String, _ action: String, _ outcome: String) {
        let event = VMEvent(machine: validIdentifier(name) ? name : "", action: action, outcome: outcome)
        events.append(event)
        if events.count > 1000 { events.removeFirst(events.count - 1000) }
        logger.info("VM operation", metadata: ["vm": .string(event.machine), "action": .string(action), "result": .string(outcome)])
        do { try JSONEncoder().encode(events).write(to: journal, options: .atomic) }
        catch { logger.warning("Could not persist event history") }
    }

    func progress(_ id: UUID?) -> JobProgress? { id.flatMap { jobs[$0] } }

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
            record(name, action, "completed")
            return result
        } catch {
            record(name, action, "failed")
            throw error
        }
    }
}

final class DownloadProgress: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let report = Activity.current
    let started = Date()
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {}
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten bytes: Int64, totalBytesExpectedToWrite total: Int64) {
        report?(JobProgress(stage: "Downloading macOS", completed: bytes, total: total,
                            bytesPerSecond: Double(bytes) / max(0.1, -started.timeIntervalSinceNow)))
    }
}
