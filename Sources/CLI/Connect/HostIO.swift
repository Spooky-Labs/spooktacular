import Darwin
import Foundation
import IOKit.storage
import SystemConfiguration

struct HostIO {
  typealias Activity = Spooktacular_Server_V1alpha1_HostActivity

  struct Disk {
    let readBytes, writtenBytes, reads, writes: UInt64
  }

  struct Link {
    let received, sent, inputErrors, outputErrors: UInt64
  }

  private var previous: (time: Double, disks: [UInt64: Disk], links: [UInt32: Link])?

  mutating func sample(network: Bool) -> Activity {
    record(at: ProcessInfo.processInfo.systemUptime, disks: Self.disks(), links: network ? Self.links() : [:])
  }

  mutating func record(at time: Double, disks: [UInt64: Disk], links: [UInt32: Link]) -> Activity {
    defer { previous = (time, disks, links) }
    var activity = Activity()
    guard let previous else { return activity }
    let seconds = time - previous.time
    guard seconds.isFinite, seconds > 0 else { return activity }

    // Check each device before summing. A hot-plug or a reset on one device can
    // be hidden by activity on another. Rebaseline only the affected group.
    func change<ID, T>(_ before: [ID: T], _ after: [ID: T], _ key: KeyPath<T, UInt64>) -> UInt64? {
      guard !after.isEmpty, before.count == after.count else { return nil }
      var total: UInt64 = 0
      for (id, reading) in after {
        let value = reading[keyPath: key]
        guard let old = before[id]?[keyPath: key], value >= old else { return nil }
        let (sum, overflow) = total.addingReportingOverflow(value - old)
        guard !overflow else { return nil }
        total = sum
      }
      return total
    }

    func rate(_ delta: UInt64?) -> UInt64? {
      guard let delta else { return nil }
      return UInt64(exactly: (Double(delta) / seconds).rounded())
    }

    if let read = rate(change(previous.disks, disks, \.readBytes)),
       let write = rate(change(previous.disks, disks, \.writtenBytes)),
       let reads = rate(change(previous.disks, disks, \.reads)),
       let writes = rate(change(previous.disks, disks, \.writes)) {
      activity.diskReadBytesPerSecond = read
      activity.diskWriteBytesPerSecond = write
      activity.diskReadOpsPerSecond = reads
      activity.diskWriteOpsPerSecond = writes
      activity.intervalSeconds = seconds
    }
    if let rx = rate(change(previous.links, links, \.received)),
       let tx = rate(change(previous.links, links, \.sent)),
       let input = change(previous.links, links, \.inputErrors),
       let output = change(previous.links, links, \.outputErrors),
       input <= UInt64.max - output {
      activity.networkReceiveBytesPerSecond = rx
      activity.networkSendBytesPerSecond = tx
      activity.networkErrors = input + output
      activity.intervalSeconds = seconds
    }
    return activity
  }

  private static func disks() -> [UInt64: Disk] {
    var iterator: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(kIOBlockStorageDriverClass),
                                       &iterator) == KERN_SUCCESS else { return [:] }
    defer { IOObjectRelease(iterator) }
    var result = [UInt64: Disk]()
    while case let driver = IOIteratorNext(iterator), driver != 0 {
      defer { IOObjectRelease(driver) }
      var device: io_registry_entry_t = 0
      guard IORegistryEntryGetParentEntry(driver, kIOServicePlane, &device) == KERN_SUCCESS else { continue }
      defer { IOObjectRelease(device) }
      // Exclude disk images and RAM-backed devices. A file-backed image's
      // underlying storage already accounts for its physical reads and writes.
      guard let info = IORegistryEntryCreateCFProperty(device, kIOPropertyProtocolCharacteristicsKey as CFString,
                                                      nil, 0)?.takeRetainedValue() as? [String: Any],
            let location = info[kIOPropertyPhysicalInterconnectLocationKey] as? String,
            [kIOPropertyInternalKey, kIOPropertyExternalKey, kIOPropertyInternalExternalKey].contains(location),
            info[kIOPropertyPhysicalInterconnectTypeKey] as? String != kIOPropertyPhysicalInterconnectTypeVirtual
      else { continue }

      var id: UInt64 = 0
      guard IORegistryEntryGetRegistryEntryID(driver, &id) == KERN_SUCCESS,
            let stats = IORegistryEntryCreateCFProperty(driver, kIOBlockStorageDriverStatisticsKey as CFString,
                                                       nil, 0)?.takeRetainedValue() as? [String: Any],
            let read = stats[kIOBlockStorageDriverStatisticsBytesReadKey] as? UInt64,
            let write = stats[kIOBlockStorageDriverStatisticsBytesWrittenKey] as? UInt64,
            let reads = stats[kIOBlockStorageDriverStatisticsReadsKey] as? UInt64,
            let writes = stats[kIOBlockStorageDriverStatisticsWritesKey] as? UInt64 else { continue }
      result[id] = Disk(readBytes: read, writtenBytes: write, reads: reads, writes: writes)
    }
    return IOIteratorIsValid(iterator) != 0 ? result : [:]
  }

  // Use ifmib(4)'s 64-bit counters once per Ethernet or Wi-Fi interface.
  // Bridges, tunnels, loopback and IP aliases would count the same traffic again.
  private static func links() -> [UInt32: Link] {
    var result = [UInt32: Link]()
    for interface in SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? [] {
      guard let type = SCNetworkInterfaceGetInterfaceType(interface) as String?,
            type == kSCNetworkInterfaceTypeEthernet as String || type == kSCNetworkInterfaceTypeIEEE80211 as String,
            let name = SCNetworkInterfaceGetBSDName(interface) as String?,
            let index = Int32(exactly: if_nametoindex(name)), index > 0 else { continue }
      var mib = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, index, IFDATA_GENERAL]
      var row = ifmibdata()
      var length = MemoryLayout<ifmibdata>.size
      guard sysctl(&mib, 6, &row, &length, nil, 0) == 0, length == MemoryLayout<ifmibdata>.size,
            row.ifmd_flags & UInt32(IFF_UP | IFF_LOOPBACK) == UInt32(IFF_UP) else { continue }
      let data = row.ifmd_data
      result[UInt32(index)] = Link(received: data.ifi_ibytes, sent: data.ifi_obytes,
                                   inputErrors: data.ifi_ierrors, outputErrors: data.ifi_oerrors)
    }
    return result
  }
}
