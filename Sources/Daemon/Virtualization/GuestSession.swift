import Foundation
import Virtualization

/// A live VM and its disk reservations. Dropping the session releases both together.
@MainActor
final class GuestSession {
    /// The object used to match Virtualization callbacks to this boot.
    let runtime: any GuestRuntime
    let saveSupport: Result<Void, Error>
    /// Data volumes reserved before boot and held through shutdown.
    let volumes: [String]
    /// Time of the completed start, absent while the VM is starting.
    var startedAt: Date?
    var hasShare = false
    var networkDisconnected = false
    let networkGroup: Network.Group?
    let relay: NetworkRelay?
    var reconnectAttempts: [Int: Int] = [:]

    /// Associate the runtime with its validated attachments before the first suspension.
    init(guest: PreparedGuest, volumes: [String], networkGroup: Network.Group? = nil, relay: NetworkRelay? = nil) {
        self.relay = relay
        self.networkGroup = networkGroup
        self.runtime = guest.runtime
        self.saveSupport = guest.saveSupport
        self.volumes = volumes
    }

    deinit { relay?.stop() }

    /// Report a stopped runtime as transitioning until the delegate confirms the outcome.
    var state: String {
        switch runtime.state {
        case .running: return "running"
        case .paused: return "paused"
        case .pausing: return "pausing"
        case .resuming: return "resuming"
        case .starting: return "starting"
        case .stopping: return "stopping"
        case .stopped: return startedAt == nil ? "starting" : "stopping"
        case .error: return "error"
        default: return "transitioning"
        }
    }

    /// Supply provisioning options only for the first boot. Never retain the password in the session.
    func boot(_ record: Machine, password: String?, delegate: VZVirtualMachineDelegate) async throws {
        guard record.firstBoot else {
            try await runtime.boot(delegate: delegate, setup: nil)
            return
        }
        guard let password, !password.isEmpty else {
            throw Failure("First boot requires a guest password.")
        }
        let setup = VZMacGuestProvisioningOptions()
        setup.username = record.user
        setup.fullName = record.account?.fullName ?? record.user
        setup.password = password
        setup.enablesRemoteLogin = record.account?.remoteLogin ?? true
        setup.logsInAutomatically = record.account?.autoLogin ?? false
        try await runtime.boot(delegate: delegate, setup: setup)
    }
}
