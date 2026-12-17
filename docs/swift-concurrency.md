# Concurrent guest operations

Start with a single read-only path, `spook stats --guest`. Suspend during the inventory request, then collect up to two independent SSH readings at a time. Keep the current OpenSSH client, the XPC wire format and the daemon's isolation. All flags and runtime changes below are proposals. The v0.4.4 EC2 Mac results are the sequential baseline.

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

### 1. Keep the Swift 6 isolation boundaries

| Owner | Responsibility | Rule at suspension points |
| --- | --- | --- |
| [CLI invocation](../Sources/CLI/CLI.swift) | Parse options, request inventory, format one snapshot and set the exit status. | Keep mutable CLI callbacks, terminal state and credentials in the parent. Pass immutable, checked `Sendable` inputs into child tasks. |
| [XPC service](../Sources/Daemon/XPCService.swift) | Check operator UID and client signature, then hand the request to the main actor. | Keep the signed daemon requirement on the client, protocol version check and one reply per request. |
| [Manager](../Sources/Daemon/Manager.swift) and [VM runtime](../Sources/Daemon/Virtualization/Runtime.swift) | Own VM references on `@MainActor`. [Hardware](../Sources/Daemon/Virtualization/Hardware.swift) uses the default main queue. | Reserve names, networks, volumes and macOS slots before suspension. Other requests can run while an actor awaits. Recheck identity after suspension and unwind reservations on failure. |
| [Remote](../Sources/CLI/Guest/Remote.swift) | Run each batch SSH command and race its deadline with Swift Subprocess and a task group. | Cancel the losing child and wait for cleanup. Leave interactive SSH in the foreground. |

Apple requires VM operations on the VM's designated queue. Keep Virtualization objects out of child tasks. Two SSH probes per invocation is a resource budget independent of the host's macOS guest limit. No additional daemon, SwiftNIO dependency or fleet scheduler is needed here.

[Virtualization queue contract](https://developer.apple.com/documentation/virtualization/vzvirtualmachine/queue) · [Swift 6 data race safety](https://www.swift.org/migration/documentation/swift-6-concurrency-migration-guide/enabledataracesafety/) · [Swift concurrency and actor isolation](https://docs.swift.org/swift-book/documentation/the-swift-programming-language/concurrency/)

### 2. Replace blocking waits on asynchronous paths

First add an async inventory request for `stats` alongside the existing synchronous transport. [XPCClient.swift](../Sources/CLI/XPCClient.swift) currently blocks on a semaphore. Keep synchronous callers working during migration. Never block a cooperative worker to wait for the new transport.

1. Create a single-use connection with the same signing requirement and response validation. Carry the existing timeout into a monotonic deadline. Keep the connection alive until the request finishes.
2. Bridge the proxy with `withCheckedThrowingContinuation` and wrap the operation in `withTaskCancellationHandler`. XPC delivers either a reply or a proxy error for a request with a reply handler. Cancellation, connection interruption, invalidation and the deadline can still race that callback.
3. Use one synchronized state transition from pending to finished. Remember cancellation that wins before registration. Take the continuation once, release the lock, then cancel the timer, invalidate the connection and resume. Ignore late replies. Never replay a timed-out mutation. The daemon may have completed it.
4. Test both callback orders, cancellation before registration and a late reply after timeout using a controlled transport. Verify one completion, one teardown and no leaked waiter. Exercise the signed client and service separately.

[Apple's XPC proxy contract](https://developer.apple.com/documentation/foundation/nsxpcproxycreating/remoteobjectproxywitherrorhandler(_:)) · [Cancellation handlers and locks](https://developer.apple.com/documentation/swift/withtaskcancellationhandler(operation:oncancel:isolation:))

Migrate readiness and provisioning separately once inventory cancellation works.

- Evaluate Network.framework’s asynchronous `NetworkConnection` for TCP greetings. Preserve the existing fragmented-banner parser, size limits and VM identity checks. Use a `ContinuousClock` deadline and suspending sleeps for SSH retries and [shutdown polling](../Sources/CLI/Commands/Lifecycle.swift).
- Review synchronous process waits in provisioning and the registry before calling them from concurrent tasks. Use Swift Subprocess for noninteractive operations where it preserves file descriptors, secret handling and teardown. Keep passwords out of arguments and logs. Do not use detached tasks to hide blocking waits.

[Apple on forward progress](https://developer.apple.com/videos/play/wwdc2021/10254/) · [Checked continuations](https://developer.apple.com/documentation/swift/checkedcontinuation) · [Networking API choices](https://developer.apple.com/documentation/technotes/tn3151-choosing-the-right-networking-api) · [ContinuousClock](https://developer.apple.com/documentation/swift/continuousclock)

### 3. Prove bounded concurrency with guest statistics

[Stats.swift](../Sources/CLI/Commands/Stats.swift) currently awaits each reading in a loop. The macOS probe itself takes two CPU samples one second apart. Benchmark before changing SSH transports.

1. Take one inventory snapshot. Preserve rows for stopped or paused guests and probe only running guests.
2. Use a task group with an initial limit of two active probes per invocation. Start one more when a result arrives. Use `addTaskUnlessCancelled` and check cancellation before launching SSH. This limit is tunable independently of macOS guest capacity.
3. Each child returns its original index and a reading or guest-specific error. Only the parent assembles the ordered sample and renders output. Keep the 15-second per-guest deadline. A failed probe must leave other readings intact.
4. Finish or cancel the current sample before starting another. Drop stale dashboard results when the selection changes. Preserve every lifecycle event even when display updates are coalesced.

**Scheduling example for the first implementation.** Pass the distinct indices of running guests. The closure captures an immutable snapshot and returns a reading or an unavailable result for ordinary guest failures. Check parent cancellation in the error path and propagate it. Preserve the existing sanitized message and collect stderr per guest before enabling overlapping probes. The current subprocess inherits stderr, so simply parallelizing the loop could interleave diagnostics.

```swift
func collect<Reading: Sendable>(
    indices: [Int],
    probe: @escaping @Sendable (Int) async throws -> Reading
) async throws -> [Int: Reading] {
    try await withThrowingTaskGroup(of: (Int, Reading).self) { group in
        var results = [Int: Reading]()
        for (position, index) in indices.enumerated() {
            if position >= 2, let (finished, reading) = try await group.next() {
                results[finished] = reading
            }
            guard group.addTaskUnlessCancelled(operation: {
                try Task.checkCancellation()
                return (index, try await probe(index))
            }) else { throw CancellationError() }
        }
        for try await (finished, reading) in group {
            results[finished] = reading
        }
        try Task.checkCancellation()
        return results
    }
}
```

Render by walking the original inventory and looking up each index. Do not iterate the results dictionary for display. Use this same operation for one-shot and watch modes. Keep the existing pull-based tick loop so a slow sample cannot overlap the next one. Task cancellation is cooperative. Test local SSH teardown independently of the task group, including timeout and Ctrl-C. A deadline cannot guarantee the remote process stopped.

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
- Update CLI help, the manual, generated command reference, DocC and release notes when options ship. Compare JSON and exit codes with v0.4.4.

## Where SwiftNIO SSH could help later

Revisit it for persistent sessions on explicitly managed VMs, fleet health polling, separate command output and exit events, and multiple concurrent channels on a verified connection. Start with a read-only metrics prototype. Require compatible authentication, independent host-key verification, safe rotation and reconnect behavior, headless credential access after reboot, and a measured advantage over concurrent and multiplexed OpenSSH. Keep interactive SSH and file transfer on OpenSSH.

[SwiftNIO SSH documentation](https://github.com/apple/swift-nio-ssh/blob/0.15.5/Sources/NIOSSH/Docs.docc/index.md) · [Apple’s Keychain guidance](https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains) · [OpenSSH connection sharing](https://man.openbsd.org/ssh_config.5#ControlMaster)
