# Concurrent guest operations

**v0.4.3 enables Swift 6 and corrects the MTU diagnostic.** The CLI and daemon retain OpenSSH and the existing XPC authorization checks. The remaining work starts with independent, read-only guest probes. All new flags below are proposals.

## What users should notice

| Priority | Operation | Expected behavior |
| --- | --- | --- |
| 1 | `spook stats --guest --watch` | Sample independent guests concurrently. Keep inventory order and identify an unavailable guest without losing the other readings. |
| 2 | `spook wait dev --authenticated` | Wait for a verified, noninteractive SSH command to succeed. Plain `wait` continues to check the greeting only. |
| 3 | `spook exec --all --jobs 2 --json -- sw_vers` | Opt into bounded parallel execution. Existing scripts retain sequential execution and their exit-code contract. |
| 4 | `spook top`, `ps --watch`, `events` | Keep navigation and cancellation responsive during slow SSH or XPC operations. |
| Later | Multiple machine setups and fleet inventory | Allow independent machines to progress together. Keep each machine’s provisioning steps ordered. |

These priorities and limits are Spooktacular design choices. The links below identify the underlying Apple and Swift guidance.

## Implementation order

### 1. Swift 6 baseline in v0.4.3

The v0.4.2 Xcode targets and SwiftPM package select Swift 5 language mode. In a local Xcode 27.3 and Swift 6.4.4 check, both unsigned targets built and all 72 Swift Testing tests passed with complete concurrency checking. The compiler flagged the service crossing the main actor in [daemon startup](../Sources/Daemon/main.swift) and the captures of `self` and `reply` in [XPCService.swift](../Sources/Daemon/XPCService.swift).

In a disposable copy of v0.4.2, the CLI built in Swift 6 before any source edits. The daemon failed at the service handoff. With the two annotations below and Swift 6 enabled on the two Xcode targets and SwiftPM package, both unsigned Release builds and all 72 tests passed. This trial did not exercise a signed system daemon or live VMs. The migration also replaces a deprecated `String(cString:)` initializer in [Credentials.swift](../Sources/CLI/Guest/Credentials.swift).

- The final service class conforms to checked `Sendable`. Its owner ID and main-actor manager references are immutable. The escaping reply closure is `@Sendable` in both the [XPC protocol](../Sources/Shared/Protocol.swift) and implementation.
- The CLI, daemon and SwiftPM tests use Swift 6. Dependencies retain their declared language modes. A global Xcode override also forced Rainbow into Swift 6 and failed there.
- Preserve the CLI signing requirement, operator UID check and one reply per request. Verify the anonymous XPC test listener and the signed client/service pair separately.
- Keep the VM manager and runtime on `@MainActor`. Apple requires each VM’s operations and delegate callbacks to use its designated serial queue. Keep the existing per-machine busy checks and two-Mac admission checks across suspension points. Reserve a slot before awaiting an install or boot and release it on failure.

[Apple on adopting strict concurrency](https://developer.apple.com/documentation/swift/adoptingswift6) · [Apple on choosing actor isolation](https://developer.apple.com/videos/play/wwdc2025/268/) · [Swift migration guide](https://www.swift.org/migration/documentation/swift-6-concurrency-migration-guide/enabledataracesafety/) · [Virtualization queue contract](https://developer.apple.com/documentation/virtualization/vzvirtualmachine/init%28configuration%3Aqueue%3A%29)

### 2. Replace blocking waits on asynchronous paths

Start with [XPCClient.swift](../Sources/CLI/XPCClient.swift) and the [SSH greeting probe](../Sources/CLI/Guest/SSH.swift). Preserve the synchronous interactive terminal handoff.

- Bridge XPC replies with a checked throwing continuation and one synchronized completion path for reply, interruption, invalidation, deadline and cancellation. Resume exactly once, outside the lock. Keep the connection alive until completion. A local timeout leaves the daemon operation’s outcome unknown.
- Evaluate Network.framework’s asynchronous `NetworkConnection` for TCP greetings. Preserve the existing fragmented-banner parser, size limits and VM identity checks. Use a `ContinuousClock` deadline and suspending sleeps for SSH retries and [shutdown polling](../Sources/CLI/Commands/Lifecycle.swift).
- Review synchronous process waits in provisioning and the registry before calling them from concurrent tasks. Use Swift Subprocess for noninteractive operations where it preserves file descriptors, secret handling and teardown. Keep passwords out of arguments and logs. Do not use detached tasks to hide blocking waits.

[Apple on forward progress](https://developer.apple.com/videos/play/wwdc2021/10254/) · [Checked continuations](https://developer.apple.com/documentation/swift/checkedcontinuation) · [Networking API choices](https://developer.apple.com/documentation/technotes/tn3151-choosing-the-right-networking-api) · [ContinuousClock](https://developer.apple.com/documentation/swift/continuousclock)

### 3. Prove bounded concurrency with guest statistics

[Stats.swift](../Sources/CLI/Commands/Stats.swift) currently awaits each reading in a loop. The macOS probe itself takes two CPU samples one second apart. Benchmark before changing SSH transports.

1. Take one inventory snapshot. Preserve rows for stopped or paused guests and probe only running guests.
2. Use a task group with an initial limit of two active probes per invocation. Start one more when a result arrives. Use `addTaskUnlessCancelled` and check cancellation before launching SSH. This limit is tunable independently of macOS guest capacity.
3. Each child returns its original index and a reading or guest-specific error. Only the parent assembles the ordered sample and renders output. Keep the 15-second per-guest deadline. A failed probe must leave other readings intact.
4. Finish or cancel the current sample before starting another. Drop stale dashboard results when the selection changes. Preserve every lifecycle event even when display updates are coalesced.

[Apple’s bounded task group example](https://developer.apple.com/videos/play/wwdc2023/10170/) · [TaskGroup scheduling and cancellation](https://developer.apple.com/documentation/swift/taskgroup)

### 4. Separate readiness, connectivity and workload health

| Signal | Evidence | Limitation |
| --- | --- | --- |
| Running | Virtualization reports a running VM | The guest may still be booting. |
| SSH greeting | The guest presents a valid SSH identification line | No user authentication yet. |
| Authenticated | Strict host verification and a harmless command such as `/usr/bin/true` succeed | Provides no evidence of outbound HTTPS. |
| Guest HTTPS | A bounded request from the guest to the required endpoint succeeds | Applies to that endpoint and request method. |
| Workload ready | A workload-specific check succeeds | A runner version check alone cannot prove registration. |

Keep the existing VM alias, strict batch host verification and user’s SSH credentials. Use one overall deadline for `wait --authenticated`. Retry transient startup failures within that budget. Fail closed on untrusted keys. OpenSSH exit 255 alone cannot identify the cause. Never auto-enroll keys while polling.

The [EC2 retest](ec2-retest.md#ec2-networking) observed HTTP 200 at host MTUs 9001 and 1500. In v0.4.3, `doctor` reads the interface and MTU locally and reports them in JSON without warning about jumbo frames. Recipes test the actual HTTPS destination in the guest. Consider an optional guest HTTPS check only when a guest and destination are explicitly selected. Never change the host network automatically.

### 5. Extend the tested pattern to batch commands

The [manual](spook.1) promises sequential execution for `exec --all`. Default `--jobs` to one, reject zero and negative values, and allow the option only with `--all`. Keep the existing single-guest path.

- Preserve literal arguments, explicit shell mode, timeout 124, interruption 130 and the first nonzero exit code in inventory order. Collect independent errors without canceling healthy peers. Never replay a command after an ambiguous disconnect.
- Give each concurrent process separate output streams. Preserve the JSON array order and 4 MiB stdout cap per guest. For the first iteration, allow `--jobs` above one only with `--json`. Capture stderr separately and serialize guest-labeled diagnostics on the parent. Bound retained results across many Linux guests by limiting the number of outstanding ordered results. Add terminal streaming only after testing output attribution and backpressure. Keep interactive input exclusive to a single foreground session.
- On cancellation, stop scheduling new work and tear down local child processes. Report that remote work may continue. Do not escalate a graceful VM shutdown automatically.

[Existing remote execution](../Sources/CLI/Guest/Remote.swift) · [Swift Subprocess](https://github.com/swiftlang/swift-subprocess) · [OpenSSH exit status](https://man.openbsd.org/ssh.1#EXIT_STATUS)

## Acceptance checks

- Use [Swift Testing async tests](https://developer.apple.com/documentation/testing/testing-asynchronous-code) and controllable probes. Hold two probes open, verify a third waits, then complete them out of order. Check stable output, cancellation, timeouts, missing replies, late callbacks and one guest failing. Avoid tests that depend on scheduler timing.
- On two disposable macOS guests, compare sequential and concurrent wall time, median and p95 across repeated samples. Record simultaneous SSH processes, CPU and memory. Check cancellation during SSH and XPC, a guest paused mid-sample and an SSH key change. Verify no stray local clients or duplicate commands.
- Simulate ten hosts with two macOS guests each plus additional Linux guests. Cap work per host and across hosts. A disconnected host has unknown state. Defer placement, leases and automatic replacement to the fleet project.
- Update CLI help, the manual, generated command reference, DocC and release notes when options ship. Compare JSON and exit codes with v0.4.2.

## Where SwiftNIO SSH could help later

Revisit it for persistent sessions on explicitly managed VMs, fleet health polling, separate command output and exit events, and multiple concurrent channels on a verified connection. Start with a read-only metrics prototype. Require compatible authentication, independent host-key verification, safe rotation and reconnect behavior, headless credential access after reboot, and a measured advantage over concurrent and multiplexed OpenSSH. Keep interactive SSH and file transfer on OpenSSH.

[SwiftNIO SSH documentation](https://github.com/apple/swift-nio-ssh/blob/0.15.5/Sources/NIOSSH/Docs.docc/index.md) · [Apple’s Keychain guidance](https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains) · [OpenSSH connection sharing](https://man.openbsd.org/ssh_config.5#ControlMaster)
