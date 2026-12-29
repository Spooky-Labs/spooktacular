import Dispatch
import Testing
@testable import SpookCore

struct HostResourcesTests {
  @Test func firstSnapshotContainsMemoryWithoutInventingCPUUsage() {
    var resources = HostResources()
    var activity = HostResources.Activity()
    resources.sample(into: &activity)
    #expect(activity.hasActiveBytes && activity.hasWiredBytes && activity.hasCompressedBytes)
    #expect(activity.wiredBytes > 0)
    #expect(!activity.hasCpuUserPercent && !activity.hasCpuSystemPercent && !activity.hasCpuIdlePercent)
  }

  @Test func cpuUsesDeltasAndIncludesNiceTimeInUserTime() {
    var resources = HostResources()
    var before = HostResources.Activity()
    resources.recordCPU((700, 10, 5, 0), into: &before)
    var after = HostResources.Activity()
    resources.recordCPU((730, 20, 55, 10), into: &after)
    #expect(after.cpuUserPercent == 40)
    #expect(after.cpuSystemPercent == 10)
    #expect(after.cpuIdlePercent == 50)
  }

  @Test func reconnectExcludesCPUTimeWhileDisconnected() {
    var resources = HostResources()
    var before = HostResources.Activity()
    resources.recordCPU((1, 2, 3, 4), into: &before)
    resources.resetCPU()
    var baseline = HostResources.Activity()
    resources.recordCPU((500, 200, 100, 4), into: &baseline)
    #expect(!baseline.hasCpuUserPercent && !baseline.hasCpuSystemPercent && !baseline.hasCpuIdlePercent)

    var next = HostResources.Activity()
    resources.recordCPU((501, 202, 101, 4), into: &next)
    #expect(next.cpuUserPercent == 25 && next.cpuSystemPercent == 50 && next.cpuIdlePercent == 25)
  }

  @Test func missingTicksResetAndIdleIntervals() {
    var resources = HostResources()
    func record(_ ticks: HostResources.Ticks?) -> HostResources.Activity {
      var activity = HostResources.Activity()
      resources.recordCPU(ticks, into: &activity)
      return activity
    }

    #expect(!record((10, 10, 10, .max)).hasCpuIdlePercent)
    #expect(!record((11, 12, 13, 0)).hasCpuIdlePercent)
    #expect(!record((11, 12, 13, 0)).hasCpuIdlePercent)
    #expect(!record(nil).hasCpuIdlePercent)
    #expect(!record((20, 20, 20, 0)).hasCpuIdlePercent)
    let idle = record((20, 20, 100, 0))
    #expect(idle.hasCpuUserPercent && idle.cpuUserPercent == 0)
    #expect(idle.hasCpuSystemPercent && idle.cpuSystemPercent == 0)
    #expect(idle.cpuIdlePercent == 100)
  }

  @Test func pressureRequiresAnUnambiguousEvent() {
    #expect(HostResources.level(for: []) == nil)
    #expect(HostResources.level(for: [.normal, .warning]) == nil)
    #expect(HostResources.level(for: .normal) == "Normal")
    #expect(HostResources.level(for: .warning) == "Warning")
    #expect(HostResources.level(for: .critical) == "Critical")
  }
}
