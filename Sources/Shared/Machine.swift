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
/// The login password travels separately in a transient ``Request/password``. Only public keys belong in this record.
struct Account: Codable {
    /// The display name, or nil to use the short login name.
    var fullName: String?
    /// Whether macOS should enable Remote Login during setup.
    var remoteLogin: Bool
    /// Whether macOS should log in to the desktop automatically.
    var autoLogin: Bool
    /// OpenSSH public keys to install after the first boot.
    var keys: [String]
    /// A persistent guest authorization was staged outside the user's home.
    var offlineKeys: Bool?
}

/// The saved identity, resource allocation, and boot settings of one VM.
///
/// The daemon persists this value across launches. Read ``Status`` for the live state. A stable ``hostAlias`` keeps SSH trust separate from a reusable IP address.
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
    let mac: String
    /// The first three octets of the reserved IPv4 /24.
    let subnet: String
    /// The guest address reserved by vmnet, ending in .10.
    var ip: String { subnet + ".10" }
    /// Whether the next start must supply macOS account provisioning options.
    var firstBoot: Bool
    /// Optional setup choices and public keys saved at creation.
    var account: Account?
    /// The number of overlays above the base disk, with nil treated as zero.
    var layers: Int?
    /// The source template name, if this machine was cloned.
    var template: String?
    /// Whether stopping the guest normally or explicitly powering it off removes its files.
    var ephemeral: Bool?
    /// Original instance ID used to authenticate a prepared Mac clone before rotating its SSH keys.
    var templateInstanceID: UUID?
    /// The identity used to distinguish machines that reuse a name.
    var instanceID: UUID?
    /// The OpenSSH host key alias, based on the instance UUID or a legacy machine name.
    var hostAlias: String { "spook-" + (instanceID?.uuidString ?? name) }
}

/// A point-in-time view of a machine and its runtime.
struct Status: Codable {
    /// The configuration associated with this observation.
    let machine: Machine
    /// The daemon's lifecycle label, such as running, paused, or stopped.
    let state: String
    /// The most recent recorded runtime or cleanup error, when available.
    var lastError: String?
    /// The time the current boot completed on the host.
    var startedAt: Date?
    /// Registered APFS mount, including when the disk is offline.
    var storageMount: String?
    /// Expected filesystem identifier of the dedicated volume.
    var storageUUID: String?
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
