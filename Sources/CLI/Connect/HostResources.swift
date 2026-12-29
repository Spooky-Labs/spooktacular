import Darwin
import Dispatch
import Synchronization

// One sampler per controller. CPU ticks span consecutive host snapshots, while
// memory and swap are point-in-time observations independent of the VM budget.
struct HostResources {
  typealias Activity = Spooktacular_Server_V1alpha1_HostActivity
  typealias Ticks = (user: UInt32, system: UInt32, idle: UInt32, nice: UInt32)

  private var previous: Ticks?
  private let pressure = PressureMonitor()

  // Reconnecting ends the CPU interval. Keep observing memory pressure.
  mutating func resetCPU() { previous = nil }

  func observePressure(_ sampling: ConnectSampling?) {
    pressure.latest.withLock { $0.sampling = sampling }
  }

  mutating func sample(into activity: inout Activity) {
    let host = mach_host_self()
    defer { mach_port_deallocate(mach_task_self_, host) }

    var cpu = host_cpu_load_info_data_t()
    let success = Self.read(&cpu) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, $1) }
    recordCPU(success ? cpu.cpu_ticks : nil, into: &activity)

    var pages = vm_statistics64_data_t()
    var size: vm_size_t = 0
    if host_page_size(host, &size) == KERN_SUCCESS, size > 0,
       Self.read(&pages, { host_statistics64(host, HOST_VM_INFO64, $0, $1) }) {
      activity.activeBytes = UInt64(pages.active_count) * UInt64(size)
      activity.wiredBytes = UInt64(pages.wire_count) * UInt64(size)
      activity.compressedBytes = UInt64(pages.compressor_page_count) * UInt64(size)
    }

    var mib = [CTL_VM, VM_SWAPUSAGE]
    var swap = xsw_usage()
    var length = MemoryLayout<xsw_usage>.size
    if sysctl(&mib, 2, &swap, &length, nil, 0) == 0, length == MemoryLayout<xsw_usage>.size {
      activity.swapUsedBytes = swap.xsu_used
    }
    if let level = pressure.latest.withLock({ $0.level }) {
      activity.memoryPressure = level
    }
  }

  // Mach's host statistics APIs measure both capacity and result size in
  // integer_t words. Reject short reads instead of recording missing counters as 0.
  private static func read<T: BitwiseCopyable>(
    _ value: inout T, _ fill: (host_info_t, UnsafeMutablePointer<mach_msg_type_number_t>) -> kern_return_t
  ) -> Bool {
    let words = MemoryLayout<T>.size / MemoryLayout<integer_t>.size
    var count = mach_msg_type_number_t(words)
    return withUnsafeMutablePointer(to: &value) { pointer in
      pointer.withMemoryRebound(to: integer_t.self, capacity: words) {
        fill($0, &count) == KERN_SUCCESS && count == words
      }
    }
  }

  mutating func recordCPU(_ now: Ticks?, into activity: inout Activity) {
    defer { previous = now }
    guard let old = previous, let now, now.user >= old.user, now.nice >= old.nice,
          now.system >= old.system, now.idle >= old.idle else { return }
    let user = Double(now.user - old.user) + Double(now.nice - old.nice)
    let system = Double(now.system - old.system)
    let idle = Double(now.idle - old.idle)
    let total = user + system + idle
    guard total > 0 else { return }
    activity.cpuUserPercent = user * 100 / total
    activity.cpuSystemPercent = system * 100 / total
    activity.cpuIdlePercent = idle * 100 / total
  }

  // Dispatch reports changes. Until macOS sends an event, the level is unknown.
  private final class PressureMonitor: Sendable {
    let latest = Mutex<(level: String?, sampling: ConnectSampling?)>((nil, nil))
    private let source = DispatchSource.makeMemoryPressureSource(eventMask: .all)

    init() {
      source.setEventHandler { [weak self] in
        guard let self else { return }
        let event = source.data
        let level = HostResources.level(for: event)
        let sampling = latest.withLock { state -> ConnectSampling? in
          guard state.level != level else { return nil }
          state.level = level
          return state.sampling
        }
        sampling?.request()
      }
      source.activate()
    }

    deinit { source.cancel() }
  }

  static func level(for event: DispatchSource.MemoryPressureEvent) -> String? {
    switch event {
    case .normal: "Normal"
    case .warning: "Warning"
    case .critical: "Critical"
    default: nil
    }
  }
}
