import Foundation
import GRPCCore
import Network
import SwiftProtobuf

typealias ServiceInvitation = Spooktacular_Server_V1alpha1_OpenService

/// One backpressured data RPC per TCP connection on the enrolled mTLS channel.
/// The destination comes exclusively from the current Mac's approved profile.
enum ServiceTunnel {
    static func run(_ client: some ConnectService.ClientProtocol, open: ServiceInvitation, port: UInt16) async throws {
        guard let port = NWEndpoint.Port(rawValue: port), port != .any else { throw ConnectProblem.denied }
        let socket = NWConnection(host: .ipv4(.loopback), port: port, using: .tcp)
        defer { socket.cancel() }
        try await withTaskCancellationHandler {
            let (states, sender) = AsyncStream<Bool>.makeStream()
            socket.stateUpdateHandler = { state in
                switch state {
                case .ready: sender.yield(true); sender.finish()
                case .failed, .cancelled, .waiting: sender.finish()
                default: break
                }
            }
            let queue = DispatchQueue(label: "com.spooktacular.service")
            socket.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 4) { sender.finish() }
            var events = states.makeAsyncIterator()
            guard await events.next() == true else { throw ConnectProblem.denied }
            var options = CallOptions.defaults
            options.timeout = .seconds(900)
            try await client.tunnel(options: options) { writer in
                try await withTaskCancellationHandler {
                    try await writer.write(.with { $0.ticket = open.ticket })
                    while !Task.isCancelled {
                        let chunk: Data? = try await withCheckedThrowingContinuation { continuation in
                            socket.receive(minimumIncompleteLength: 1, maximumLength: 32768) { data, _, _, error in
                                if let error { continuation.resume(throwing: error) }
                                else { continuation.resume(returning: data) }
                            }
                        }
                        guard let chunk, !chunk.isEmpty else { return }
                        try await writer.write(.with { $0.payload = chunk })
                    }
                } onCancel: { socket.cancel() }
            } onResponse: { response in
                defer { socket.cancel() }
                for try await message in response.messages {
                    guard (1...32768).contains(message.payload.count) else { throw ConnectProblem.invalid }
                    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                        socket.send(content: message.payload, completion: .contentProcessed { error in
                            if let error { continuation.resume(throwing: error) }
                            else { continuation.resume() }
                        })
                    }
                }
            }
        } onCancel: { socket.cancel() }
    }
}
