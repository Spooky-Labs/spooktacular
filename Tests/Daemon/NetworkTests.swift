import Foundation
import Testing
@testable import SpookCore

@Suite("Guest network selection")
struct NetworkTests {
    @Test func onlyCanonicalGuestSubnetsCanBeReattached() {
        for pool in ["192.168", "172.30", "10.231"] {
            #expect(Network.validSubnet("\(pool).64"))
            #expect(Network.validSubnet("\(pool).254"))
        }
        for subnet in ["192.168.63", "192.168.255", "10.0.64", "10.231.064", "10.231.+64",
                       "10.231..64", "10.231.64.", "10.231.", "10.231.64.1", ""] {
            #expect(!Network.validSubnet(subnet))
        }
    }

    // Darwin omits zero octets from masks and pads each sockaddr to a four-byte boundary.
    private func message(_ address: [UInt8], mask: [UInt8]? = nil, cached: Bool = false) -> Data {
        var header = rt_msghdr()
        header.rtm_version = UInt8(RTM_VERSION)
        header.rtm_type = UInt8(RTM_GET)
        header.rtm_addrs = RTA_DST | RTA_GATEWAY
        if cached { header.rtm_flags |= RTF_WASCLONED }
        var addresses: [UInt8] = [16, UInt8(AF_INET), 0, 0] + address + Array(repeating: 0, count: 8)
        addresses += [6, UInt8(AF_LINK), 0, 0, 0, 0, 0, 0]
        if let mask {
            header.rtm_addrs |= RTA_NETMASK
            addresses += [mask.isEmpty ? 0 : UInt8(4 + mask.count), 0, 0, 0] + mask
            while addresses.count % 4 != 0 { addresses.append(0) }
        } else {
            header.rtm_flags |= RTF_HOST
        }
        header.rtm_msglen = UInt16(MemoryLayout<rt_msghdr>.size + addresses.count)
        return withUnsafeBytes(of: header) { Data($0) } + Data(addresses)
    }

    @Test func handlesVPNRoutesAndExplicitHosts() throws {
        let dump = message([192,168,64,0], mask: [255,255,254]) + message([192,168,66,10])
        let routes = try Network.decodeRoutes(dump)
        #expect(try Network.allocate(excluding: [], destinations: routes) == "192.168.67")
        #expect(try Network.allocate(excluding: ["192.168.67"], destinations: routes) == "192.168.68")
    }

    @Test func excludesDefaultsAndCachedRoutes() throws {
        let dump = message([0,0,0,0], mask: []) + message([0,0,0,0], mask: [128])
            + message([128,0,0,0], mask: [128]) + message([192,168,64,11], cached: true)
        #expect(try Network.decodeRoutes(dump).isEmpty)
    }

    @Test func skipsOverlappingPools() throws {
        let routes = try Network.decodeRoutes(message([192,168,0,0], mask: [255,255]))
        #expect(try Network.allocate(excluding: [], destinations: routes) == "172.30.64")
        let other = message([172,30,0,0], mask: [255,255]) + message([10,0,0,0], mask: [255])
        let all = try routes + Network.decodeRoutes(other)
        #expect(throws: Failure.self) { try Network.allocate(excluding: [], destinations: all) }
    }

    @Test func rejectsPartialOrMalformedMessages() {
        let valid = message([192,168,64,0], mask: [255,255,255])
        var badAddress = valid
        badAddress[MemoryLayout<rt_msghdr>.size] = 255
        for dump in [valid.dropLast(), valid + valid.dropLast(), Data(count: MemoryLayout<rt_msghdr>.size), badAddress] {
            #expect(throws: Failure.self) { try Network.decodeRoutes(dump) }
        }
    }
}
