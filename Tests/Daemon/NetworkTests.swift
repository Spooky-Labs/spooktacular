import Foundation
import Testing
import vmnet
@testable import SpookCore

@Suite("Guest network selection")
struct NetworkTests {
    @Test(arguments: [
        ("192.168/16", "172.30.64"), ("192.168.64/23", "192.168.66"),
        ("192.168.64.10/32", "192.168.65"), ("default", "192.168.64"),
        ("0/1", "192.168.64"), ("128/1", "192.168.64")
    ])
    func routeOverlap(route: String, subnet: String) throws {
        #expect(try Network.allocate(excluding: [], destinations: [route]) == subnet)
    }

    @Test func retriesOnlyConflicts() throws {
        var machine = sample()
        var attempts = [String]()
        let selected = try Network.reserve(&machine, excluding: ["192.168.65"], destinations: []) { vm in
            attempts.append(vm.subnet)
            if attempts.count == 1 {
                throw Network.ReservationFailure(subnet: vm.subnet, code: vmnet_return_t.VMNET_FAILURE.rawValue)
            }
            return vm.subnet
        }
        #expect(attempts == ["192.168.64", "192.168.66"])
        #expect(selected == machine.subnet)
        #expect(throws: Failure.self) {
            try Network.reserve(&machine, excluding: [], destinations: []) { _ -> Bool in throw Failure("bad configuration") }
        }
        #expect(machine.subnet == selected)
        #expect(throws: Failure.self) {
            try Network.allocate(excluding: [], destinations: ["192.168/16", "172.30/16", "10/8"])
        }
    }
}
