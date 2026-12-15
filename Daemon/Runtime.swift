import Foundation
import Virtualization

// Boundary between the daemon's state machine and a live hypervisor.
@MainActor
protocol GuestRuntime: AnyObject {
    var state: VZVirtualMachine.State { get }
    func boot(delegate: VZVirtualMachineDelegate, setup: VZMacGuestProvisioningOptions?) async throws
    func install(from image: URL) async throws
    func pause() async throws
    func resume() async throws
    func stop() async throws
    func requestStop() throws
}

extension VZVirtualMachine: GuestRuntime {
    func boot(delegate: VZVirtualMachineDelegate, setup: VZMacGuestProvisioningOptions?) async throws {
        self.delegate = delegate
        if let setup {
            let options = VZMacOSVirtualMachineStartOptions()
            try options.setGuestProvisioning(setup)
            try await start(options: options)
        } else {
            try await start()
        }
    }

    func install(from image: URL) async throws {
        try await VZMacOSInstaller(virtualMachine: self, restoringFromImageAt: image).install()
    }
}
