import Foundation
import Virtualization
import vmnet

/// One datagram socket per boot. Only the immutable guest handle goes to VZ.
/// All mutable vmnet, filter and forwarding state is confined to queue.
final class NetworkRelay: @unchecked Sendable {
    let guest: FileHandle
    private let peer: FileHandle
    private let provider: VZVmnetNetworkDeviceAttachment
    private let machine: Machine
    private let queue = DispatchQueue(label: "com.spooktacular.network")
    private var filter: PacketPolicy
    private var counters = NetworkTraffic()
    private var backend: OpaquePointer?
    private var source: DispatchSourceRead?
    private var buffer = [UInt8]()
    private var lastRefresh: UInt64?
    private var waitingForGuest = false
    private var bindings = [ServiceBinding]()
    private var waiting: AsyncStream<Bool>.Continuation?

    var traffic: NetworkTraffic {
        queue.sync {
            var value = counters
            value.listening = bindings.filter(\.ready).map(\.service.name)
            return value
        }
    }

    @MainActor init(_ machine: Machine) throws {
        self.machine = machine
        filter = try PacketPolicy(machine)
        provider = try Network.attachment([machine])
        var pair = [Int32](repeating: 0, count: 2)
        guard socketpair(AF_UNIX, SOCK_DGRAM, 0, &pair) == 0 else { throw Failure("Cannot open guest packet channel.") }
        guest = FileHandle(fileDescriptor: pair[0], closeOnDealloc: true)
        peer = FileHandle(fileDescriptor: pair[1], closeOnDealloc: true)
        // A default local datagram receive queue can fill after two Ethernet
        // frames. Size both directions for bursts without changing host sysctls.
        for fd in pair {
            var capacity: Int32 = 256 * 1024
            guard setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &capacity, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
                throw Failure("Cannot prepare guest packet buffers.")
            }
        }
    }

    func matches(_ other: Machine) -> Bool {
        machine.sameNetwork(as: other) && machine.mac == other.mac && machine.instanceID == other.instanceID
    }

    func start() async throws {
        let (stream, completion) = AsyncStream<Bool>.makeStream()
        queue.async { [self] in
            guard self.backend == nil else { completion.finish(); return }
            self.waiting = completion
            let options = xpc_dictionary_create(nil, nil, 0)
            xpc_dictionary_set_bool(options, vmnet_allocate_mac_address_key, false)
            self.backend = vmnet_interface_start_with_network(self.provider.network, options, self.queue) { [weak self] code, params in
                guard let self, self.waiting != nil else { return }
                let size = params.map { xpc_dictionary_get_uint64($0, vmnet_max_packet_size_key) } ?? 0
                guard code == .VMNET_SUCCESS, (1514...65536).contains(size) else { self.stopNow(); return }
                self.attach(Int(size))
            }
            if self.backend == nil { self.stopNow() }
            self.queue.asyncAfter(deadline: .now() + 10) { [weak self] in
                if self?.waiting != nil { self?.stopNow() }
            }
        }
        for await _ in stream { return }
        stop()
        throw Failure("Cannot start restricted networking. Check vmnet and service bind addresses and ports.")
    }

    private func attach(_ capacity: Int) {
        guard let backend else { stopNow(); return }
        buffer = [UInt8](repeating: 0, count: capacity + 1)
        let result = vmnet_interface_set_event_callback(backend, .VMNET_INTERFACE_PACKETS_AVAILABLE, queue) { [weak self] _, _ in
            self?.pump(outbound: false)
        }
        guard result == .VMNET_SUCCESS else { stopNow(); return }
        let reader = DispatchSource.makeReadSource(fileDescriptor: peer.fileDescriptor, queue: queue)
        reader.setEventHandler { [weak self] in self?.pump(outbound: true) }
        reader.setCancelHandler { [peer] in try? peer.close() }
        source = reader
        reader.resume()
        do {
            for service in machine.network?.policy?.services ?? [] {
                let binding = try ServiceBinding(service, machine: machine, queue: queue)
                bindings.append(binding)
                binding.start { [weak self] ok in
                    guard let self else { return }
                    if ok { self.checkReady() }
                    else if self.waiting != nil { self.stopNow() }
                    else { self.counters.errors &+= 1 }
                }
            }
            checkReady()
        } catch { stopNow() }
    }

    private func checkReady() {
        guard bindings.allSatisfy(\.ready) else { return }
        waiting?.yield(true)
        waiting?.finish()
        waiting = nil
    }

    func stop() {
        queue.async { self.stopNow() }
    }

    private func stopNow() {
        let startup = waiting
        waiting = nil
        bindings.forEach { $0.stop() }
        bindings.removeAll()
        source?.cancel()
        source = nil
        if let backend {
            self.backend = nil
            _ = vmnet_interface_set_event_callback(backend, .VMNET_INTERFACE_PACKETS_AVAILABLE, nil, nil)
            let result = vmnet_stop_interface(backend, queue) { _ in startup?.finish() }
            if result == .VMNET_SUCCESS {
                if let startup { queue.asyncAfter(deadline: .now() + 3) { startup.finish() } }
                return
            }
        }
        startup?.finish()
    }

    private static func addresses() -> Set<UInt32>? {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let head else { return nil }
        defer { freeifaddrs(head) }
        var result = Set<UInt32>()
        var current: UnsafeMutablePointer<ifaddrs>? = head
        while let entry = current?.pointee {
            if let address = entry.ifa_addr, address.pointee.sa_family == AF_INET {
                result.insert(address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                    UInt32(bigEndian: $0.pointee.sin_addr.s_addr)
                })
            }
            current = entry.ifa_next
        }
        return result
    }

    // Hold at most one frame under backpressure. Leave the rest in vmnet,
    // preserve order, and let other queue work (especially stop) proceed.
    private func deliver(_ frame: UnsafeRawBufferPointer, retry: Int = 0) -> Bool {
        if send(peer.fileDescriptor, frame.baseAddress, frame.count, MSG_DONTWAIT) == frame.count {
            counters.received &+= UInt64(frame.count)
            return true
        }
        let code = errno
        guard retry < 5, code == ENOBUFS || code == EAGAIN || code == EINTR else {
            counters.errors &+= 1
            return true
        }
        let saved = Data(frame)
        waitingForGuest = true
        queue.asyncAfter(deadline: .now() + .milliseconds(1 << retry)) { [weak self] in
            guard let self, self.backend != nil else { return }
            self.waitingForGuest = false
            if saved.withUnsafeBytes({ self.deliver($0, retry: retry + 1) }) {
                self.pump(outbound: false)
            }
        }
        return false
    }

    // Bound each turn so shutdown, listeners and the other direction make progress.
    private func pump(outbound: Bool) {
        guard let backend, outbound || !waitingForGuest else { return }
        let now = DispatchTime.now().uptimeNanoseconds / 1_000_000_000
        if lastRefresh != now {
            filter.hostAddresses = Self.addresses()
            lastRefresh = now
        }
        for _ in 0..<32 {
            let more = buffer.withUnsafeMutableBytes { (bytes: UnsafeMutableRawBufferPointer) -> Bool in
                var vector = iovec(iov_base: bytes.baseAddress, iov_len: bytes.count - 1)
                return withUnsafeMutablePointer(to: &vector) { ptr in
                    var count: Int32 = 1
                    var pkt = vmpktdesc(vm_pkt_size: bytes.count - 1, vm_pkt_iov: ptr, vm_pkt_iovcnt: 1, vm_flags: 0)
                    let size: Int
                    if outbound {
                        size = recv(peer.fileDescriptor, bytes.baseAddress, bytes.count, MSG_DONTWAIT)
                        if size < 0 {
                            if errno != EAGAIN && errno != EINTR { counters.errors &+= 1 }
                            return false
                        }
                    } else {
                        guard vmnet_read(backend, &pkt, &count) == .VMNET_SUCCESS else {
                            counters.errors &+= 1
                            return false
                        }
                        guard count == 1 else { return false }
                        size = pkt.vm_pkt_size
                    }
                    guard size > 0, size < bytes.count,
                          filter.accepts(UnsafeRawBufferPointer(start: bytes.baseAddress, count: size), outbound: outbound, now: now) else {
                        counters.denied &+= 1
                        return true
                    }
                    if outbound {
                        pkt.vm_pkt_size = size
                        ptr.pointee.iov_len = size
                        if vmnet_write(backend, &pkt, &count) == .VMNET_SUCCESS && count == 1 { counters.sent &+= UInt64(size) }
                        else { counters.errors &+= 1 }
                        return true
                    }
                    return deliver(UnsafeRawBufferPointer(start: bytes.baseAddress, count: size))
                }
            }
            if !more { return }
        }
        if !outbound { queue.async { [weak self] in self?.pump(outbound: false) } }
    }
}
