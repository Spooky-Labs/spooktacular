import Foundation
import Virtualization

/// The number of bytes in a gibibyte.
let gib: UInt64 = 1 << 30

/// The guest operating system that determines the boot loader and virtual devices.
enum Guest: String, Codable {
    /// Boot a virtual Mac with a saved platform identity.
    case macos
    /// Boot an installed Linux disk using EFI.
    case linux
}

/// First-boot settings for the initial macOS administrator.
///
/// The login password travels separately in a transient ``Request/password``.
struct Account: Codable {
    /// The display name, or nil to use the short login name.
    var fullName: String?
    /// Whether macOS should enable Remote Login during setup.
    var remoteLogin: Bool
    /// Whether macOS should log in to the desktop automatically.
    var autoLogin: Bool
    /// A persistent guest authorization was staged outside the user's home.
    var offlineKeys: Bool?
}

/// Only network intent crosses XPC. The daemon owns reservations and network handles.
struct GuestNetwork: Codable, Equatable, Sendable {
    enum Mode: String, Codable, Sendable, CaseIterable {
        case shared, restricted, dual, hostOnly = "host-only", privateLAN = "private", none

        var supportsReservation: Bool { self == .shared || self == .restricted || self == .hostOnly }

        func validateDedicatedStorage() throws {
            if requiresLocalLibrary {
                throw Failure("Dual, private and restricted networks require a local library VM.", code: 2)
            }
        }

        var requiresLocalLibrary: Bool {
            switch self {
            case .dual, .privateLAN, .restricted: true
            case .shared, .hostOnly, .none: false
            }
        }
    }
    let mode: Mode
    var group: String?
    var policy: NetworkPolicy?
    var pooled: Bool?
    var address: String?

    var reservation: (prefix: String, last: Int)? {
        guard let address, NetworkPolicy.address(address) != nil,
              let dot = address.lastIndex(of: "."), let last = Int(address[address.index(after: dot)...]),
              (10...254).contains(last) else { return nil }
        return (String(address[..<dot]), last)
    }

    static func usableAdapter(_ address: String) -> Bool {
        guard address.wholeMatch(of: #/([0-9a-f]{2}:){5}[0-9a-f]{2}/#) != nil,
              let first = UInt8(address.prefix(2), radix: 16), first & 1 == 0 else { return false }
        return address != "00:00:00:00:00:00" && address != "02:00:00:00:00:00"
    }

    func validate() throws {
        guard (mode == .restricted) == (policy != nil) else {
            throw Failure("Choose --network restricted with a --network-policy file.", code: 2)
        }
        try policy?.validate()
        if address != nil && (reservation == nil || !mode.supportsReservation) {
            throw Failure("Choose an IPv4 reservation ending in 10 through 254 for shared, restricted or host-only mode.", code: 2)
        }
        if pooled != nil && (pooled != true || mode != .privateLAN) {
            throw Failure("Only managed private networks can reserve extra leases.")
        }
        if mode == .privateLAN {
            guard let group, validIdentifier(group) else {
                throw Failure("Private networking requires a valid --network-group name.", code: 2)
            }
        } else if group != nil {
            throw Failure("Use --network-group only with private networking.", code: 2)
        }
    }
}

/// The saved identity, resource allocation, and boot settings of one VM.
///
/// The daemon persists this value across launches. Read ``Status`` for the live state.
struct Machine: Codable {
    /// Default RAM in whole GiB for new guests, bounded by the host's per-VM limit.
    static var defaultMemoryGiB: UInt64 {
        min(8, VZVirtualMachineConfiguration.maximumAllowedMemorySize / gib)
    }

    /// The operator-visible identifier and library directory name.
    let name: String
    /// The operating system installed on the boot disk.
    let guest: Guest
    /// The short login name used for guest connections.
    let user: String
    /// The number of virtual processors assigned at launch.
    let cpus: Int
    /// Guest RAM in bytes.
    let memory: UInt64
    /// The virtual disk capacity in bytes, independent of host allocation.
    let disk: UInt64
    /// The virtual Ethernet address used for the DHCP reservation.
    var mac: String
    /// Only shared guests encode the legacy prefix. Older readers must reject other modes.
    var subnet: String?
    var network: GuestNetwork?
    var hostOnlySubnet: String?
    var groupAddress: Int?
    struct ManagementNIC: Codable, Equatable, Sendable {
        let prefix: String
        let mac: String
        var ip: String { prefix + ".10" }
    }
    var management: ManagementNIC?
    var prefixes: [String] { [prefix, management?.prefix].compactMap { $0 } }
    var mode: GuestNetwork.Mode { network?.mode ?? .shared }
    var prefix: String? {
        switch mode {
        case .shared: subnet
        case .dual, .restricted, .hostOnly, .privateLAN: hostOnlySubnet
        case .none: nil
        }
    }
    var ip: String? { prefix.map { "\($0).\(groupAddress ?? network?.reservation?.last ?? 10)" } }
    var cidr: String? { prefix.map { $0 + ".0/24" } }
    var addressLabel: String { ip ?? "—" }

    func sameNetwork(as other: Machine) -> Bool {
        network == other.network && subnet == other.subnet && hostOnlySubnet == other.hostOnlySubnet
            && groupAddress == other.groupAddress && management == other.management
    }
    /// Whether the next start must supply macOS account provisioning options.
    var firstBoot: Bool
    /// Optional setup choices saved at creation.
    var account: Account?
    /// The number of overlays above the base disk, with nil treated as zero.
    var layers: Int?
    /// The source template name, if this machine was cloned.
    var template: String?
    /// Whether stopping the guest normally or explicitly powering it off removes its files.
    var ephemeral: Bool?
    /// Single-use, host-local Virtualization state. Never copied into templates.
    var savedState: UUID?
    /// The identity used to distinguish machines that reuse a name.
    var instanceID: UUID?
    /// Digest of the OCI manifest from which this disk lineage was cloned.
    var imageDigest: String?
    /// An offline payload may still be present. Missing on legacy records.
    var stagedUserData: Bool?
}

/// A point-in-time view of a machine and its runtime.
struct Status: Codable {
    /// The configuration associated with this observation.
    let machine: Machine
    /// The daemon's lifecycle label, such as running, paused, or stopped.
    let state: String
    /// Paused VMs retain their slot. Suspended VMs have released it.
    var isActive: Bool { !["stopped", "suspended", "unavailable"].contains(state) }
    /// The most recent recorded runtime or cleanup error, when available.
    var lastError: String?
    /// The time the current boot completed on the host.
    var startedAt: Date?
    /// Registered APFS mount, including when the disk is offline.
    var storageMount: String?
    /// Expected filesystem identifier of the dedicated volume.
    var storageUUID: String?
    /// Network attachment lifecycle only. A guest service can still be unavailable.
    var networkState: String?
    var traffic: NetworkTraffic?
    /// Apple's configuration check for a live macOS guest, independent of suspend eligibility.
    var saveRestoreConfigurationSupported: Bool?
}

/// One file in a validated boot chain or an independent data disk.
struct DiskDetails: Codable {
    /// Library filename, without the host path.
    let name: String
    /// DiskImageKit's detected base or overlay format.
    let format: String
    /// Capacity in bytes visible to the guest.
    let capacity: Int
    /// Blocks allocated on the host in bytes, potentially shared by APFS clones.
    let allocated: UInt64
    /// ASIF identity when available.
    let uuid: UUID?
    /// Identifier of the expected underlying ASIF layer.
    let parent: UUID?
    /// Name of the machine currently holding this volume.
    var machine: String?
}
