import Foundation
import Network

/// A listener cannot change its bind address or follow a new VM. Both sides and
/// all callbacks use the owning relay's serial queue. One in-flight send per direction.
final class ServiceBinding: @unchecked Sendable {
    let service: NetworkPolicy.Service
    private let listener: NWListener
    private let queue: DispatchQueue
    private let destination: NWEndpoint
    private let source: NWEndpoint
    private var clients = [ObjectIdentifier: Pair]()
    private(set) var ready = false
    private var stopped = false

    init(_ service: NetworkPolicy.Service, machine: Machine, queue: DispatchQueue) throws {
        self.queue = queue
        self.service = service
        guard let ip = machine.ip, let prefix = machine.prefix,
              let host = IPv4Address(service.address), let guest = IPv4Address(ip),
              let router = IPv4Address(prefix + ".1"), let port = NWEndpoint.Port(rawValue: service.hostPort),
              let target = NWEndpoint.Port(rawValue: service.guestPort) else { throw Failure("Invalid network binding.") }
        let params: NWParameters = service.transport == .tcp ? .tcp : .udp
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(host), port: port)
        listener = try NWListener(using: params)
        destination = .hostPort(host: .ipv4(guest), port: target)
        source = .hostPort(host: .ipv4(router), port: .any)
    }

    func start(changed: @escaping @Sendable (Bool) -> Void) {
        listener.stateUpdateHandler = { [weak self] state in
            guard let self, !self.stopped else { return }
            switch state {
            case .ready: self.ready = true
            case .failed, .cancelled, .waiting: self.ready = false
            default: return
            }
            changed(self.ready)
        }
        listener.newConnectionHandler = { [weak self] client in
            guard let self, self.ready, self.clients.count < 64 else { client.cancel(); return }
            let params: NWParameters = self.service.transport == .tcp ? .tcp : .udp
            params.requiredLocalEndpoint = self.source
            let upstream = NWConnection(to: self.destination, using: params)
            let key = ObjectIdentifier(client)
            let pair = Pair(client, upstream, udp: self.service.transport == .udp, queue: self.queue)
            self.clients[key] = pair
            pair.start { [weak self] in self?.clients[key] = nil }
        }
        listener.start(queue: queue)
    }

    func stop() {
        stopped = true
        ready = false
        listener.cancel()
        let active = clients
        clients.removeAll()
        active.values.forEach { $0.stop() }
    }

    private final class Pair: @unchecked Sendable {
        let client: NWConnection
        let upstream: NWConnection
        let udp: Bool
        let queue: DispatchQueue
        let timer: DispatchSourceTimer
        var finished: (@Sendable () -> Void)?
        var halves = 0
        init(_ client: NWConnection, _ upstream: NWConnection, udp: Bool, queue: DispatchQueue) {
            self.client = client
            self.upstream = upstream
            self.udp = udp
            self.queue = queue
            timer = DispatchSource.makeTimerSource(queue: queue)
        }

        func start(finish: @escaping @Sendable () -> Void) {
            finished = finish
            timer.setEventHandler { [weak self] in self?.stop() }
            timer.schedule(deadline: .now() + 15)
            timer.resume()
            for connection in [client, upstream] {
                connection.stateUpdateHandler = { [weak self] state in
                    switch state {
                    case .failed, .cancelled: self?.stop()
                    default: break
                    }
                }
                connection.start(queue: queue)
            }
            pipe(client, upstream)
            pipe(upstream, client)
        }

        func stop() {
            guard let finished else { return }
            self.finished = nil
            timer.cancel()
            client.cancel()
            upstream.cancel()
            finished()
        }

        func pipe(_ from: NWConnection, _ to: NWConnection) {
            let receive: @Sendable (Data?, NWConnection.ContentContext?, Bool, NWError?) -> Void = { [weak self] data, _, complete, error in
                guard let self, self.finished != nil else { return }
                guard error == nil, data != nil || (complete && !self.udp) else { self.stop(); return }
                self.timer.schedule(deadline: .now() + (self.udp ? 30 : 300))
                let eof = complete && !self.udp
                to.send(content: data, contentContext: eof ? .finalMessage : .defaultMessage,
                        isComplete: true, completion: .contentProcessed { [weak self] error in
                    guard let self, self.finished != nil else { return }
                    if error != nil { self.stop(); return }
                    if eof {
                        self.halves += 1
                        if self.halves == 2 { self.stop() }
                    } else { self.pipe(from, to) }
                })
            }
            if udp { from.receiveMessage(completion: receive) }
            else { from.receive(minimumIncompleteLength: 1, maximumLength: 65536, completion: receive) }
        }
    }
}
