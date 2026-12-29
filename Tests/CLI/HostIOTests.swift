import Testing
@testable import SpookCore

struct HostIOTests {
  private let baseline = HostIO.Disk(readBytes: 1_000, writtenBytes: 2_000, reads: 100, writes: 200)
  private let busy = HostIO.Disk(readBytes: 1_500, writtenBytes: 2_600, reads: 104, writes: 210)
  private let link = HostIO.Link(received: 5_000, sent: 9_000, inputErrors: 20, outputErrors: 3)

  @Test func ratesUseElapsedTimeAndNetworkErrorsRemainCounts() {
    var io = HostIO()
    let first = io.record(at: 11, disks: [1: baseline, 2: baseline], links: [3: link])
    #expect(!first.hasIntervalSeconds && !first.hasDiskReadBytesPerSecond && !first.hasNetworkErrors)
    let second = io.record(at: 13.5, disks: [1: busy, 2: busy], links: [
      3: .init(received: 10_000, sent: 10_000, inputErrors: 21, outputErrors: 5)
    ])
    #expect(second.intervalSeconds == 2.5)
    #expect(second.diskReadBytesPerSecond == 400)
    #expect(second.diskWriteBytesPerSecond == 480)
    #expect(second.diskReadOpsPerSecond == 3)
    #expect(second.diskWriteOpsPerSecond == 8)
    #expect(second.networkReceiveBytesPerSecond == 2_000)
    #expect(second.networkSendBytesPerSecond == 400)
    #expect(second.networkErrors == 3)
  }

  @Test func diskResetHiddenByAnotherDeviceAndInterfaceChangeRebaselineIndependently() {
    var io = HostIO()
    _ = io.record(at: 1, disks: [1: busy, 2: baseline], links: [3: link])
    let reset = io.record(at: 2, disks: [1: baseline, 2: busy], links: [3: link])
    #expect(!reset.hasDiskReadBytesPerSecond && !reset.hasDiskWriteOpsPerSecond)
    #expect(reset.hasNetworkSendBytesPerSecond && reset.networkSendBytesPerSecond == 0)
    let changed = io.record(at: 3, disks: [1: busy, 2: busy], links: [4: link])
    #expect(changed.diskReadBytesPerSecond == 500)
    #expect(!changed.hasNetworkReceiveBytesPerSecond && !changed.hasNetworkErrors)
    let removed = io.record(at: 4, disks: [2: busy], links: [:])
    #expect(!removed.hasIntervalSeconds)
    let idle = io.record(at: 5, disks: [2: busy], links: [4: link])
    #expect(idle.hasDiskWriteBytesPerSecond && idle.diskWriteBytesPerSecond == 0)
    #expect(!idle.hasNetworkReceiveBytesPerSecond)
  }

  @Test(arguments: [0.0, -1.0, Double.infinity, Double.nan])
  func invalidDurationDoesNotProduceRates(duration: Double) {
    var io = HostIO()
    _ = io.record(at: 0, disks: [1: baseline], links: [3: link])
    let activity = io.record(at: duration, disks: [1: busy], links: [3: link])
    #expect(!activity.hasIntervalSeconds && !activity.hasDiskReadOpsPerSecond && !activity.hasNetworkErrors)
  }
}
