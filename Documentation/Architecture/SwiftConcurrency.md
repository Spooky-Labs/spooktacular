# 🔄 Concurrent VM operations

The CLI reads inventory, allocation and event snapshots over authenticated XPC. Live commands suspend while waiting for the service. There are no guest SSH connections or remote probes to manage. A guest reports workload completion through its own tools.

![The CLI hands off a start request to the local daemon while the VM continues independently.](../Assets/run.svg)

## Swift 6 isolation boundaries

| Owner | Responsibility | Rule at suspension points |
| --- | --- | --- |
| [CLI invocation](../../Sources/CLI/CLI.swift) | Parse options, request inventory, format one snapshot and set the exit status. | Keep mutable CLI callbacks, terminal state and credentials in the parent. Pass immutable, checked `Sendable` inputs into child tasks. |
| [XPC service](../../Sources/Daemon/XPCService.swift) | Check operator UID and client signature, then hand the request to the main actor. | Keep the signed daemon requirement on the client, protocol version check and one reply per request. |
| [Manager](../../Sources/Daemon/Manager.swift) and [VM runtime](../../Sources/Daemon/Virtualization/Runtime.swift) | Own VM references on `@MainActor`. [Hardware](../../Sources/Daemon/Virtualization/Hardware.swift) uses the default main queue. | Reserve names, networks, volumes and macOS slots before suspension. Other requests can run while an actor awaits. Recheck identity after suspension and unwind reservations on failure. |

Keep Virtualization objects on the VM’s designated queue. Use service snapshots to report host and allocation data.

[Virtualization queue contract](https://developer.apple.com/documentation/virtualization/vzvirtualmachine/queue) · [Swift 6 data race safety](https://www.swift.org/migration/documentation/swift-6-concurrency-migration-guide/enabledataracesafety/) · [Swift concurrency and actor isolation](https://docs.swift.org/swift-book/documentation/the-swift-programming-language/concurrency/)

## Cancellable service requests

[XPCClient.swift](../../Sources/CLI/XPCClient.swift) shares connection setup and response decoding between the synchronous client and the async transport. Stats, the dashboard, watches and journal reads use the latter. Synchronous commands retain the blocking client.

1. Create a single-use connection with the same signing requirement and response validation. Carry the existing timeout into a monotonic deadline. Keep the connection alive until the request finishes.
2. Bridge the proxy with `withCheckedThrowingContinuation` and wrap the operation in `withTaskCancellationHandler`. XPC delivers either a reply or a proxy error for a request with a reply handler. Cancellation, connection interruption, invalidation and the deadline can still race that callback.
3. Use one synchronized state transition from pending to finished. Remember cancellation that wins before registration. Take the continuation once, release the lock, then cancel the timer, invalidate the connection and resume. Ignore late replies. Never replay a timed-out mutation. The daemon may have completed it.
4. Test both callback orders, cancellation before registration and a late reply after timeout using a controlled transport. Verify one completion, one teardown and no leaked waiter. Exercise the signed client and service separately.

[Apple's XPC proxy contract](https://developer.apple.com/documentation/foundation/nsxpcproxycreating/remoteobjectproxywitherrorhandler(_:)) · [Cancellation handlers and locks](https://developer.apple.com/documentation/swift/withtaskcancellationhandler(operation:oncancel:isolation:))

## Connector sessions

[`spook connect`](../../Sources/CLI/Connect/Connection.swift) owns the stream, sampling task and command tasks. When a stream ends, it cancels and joins its children before starting another session. The [controller actor](../../Sources/CLI/Connect/Controller.swift) serializes journal updates and protects in-flight workload IDs. Check cancellation and revalidate the binding after a suspension, before publishing a runner ticket or opening a service tunnel.

A separate cleanup task runs across reconnects. If the stream ends while a runner is waiting for a ticket, a late reply must never reach the guest. If the cancelled task cannot remove the disposable VM, the controller records an expired deadline. Cleanup retries from the journal, including after a restart. The service checks the exact instance before it removes or stops a VM.

The journal keeps replay results for the current session. On a new session ID it drops completed and rejected records, retaining unresolved outcomes, active bindings and retired IDs. At the start limit, the connector reports draining and reserves space for stop and drain commands. See the [connector tests](../../Tests/CLI/ConnectTests.swift) for cancellation, recovery and replay cases.

## Verification

[Swift tests](../../Tests/CLI/ConcurrencyTests.swift) exercise early, late and simultaneous replies, cancellation before submission, cancellation while waiting and protocol mismatches. [Workflow tests](../../Tests/CLI/WorkflowTests.swift) cover timers, inventory, stats and event streaming. On a disposable host, compare `spook stats --json` with `spook ps -a --json` and interrupt a watch during refresh. The CLI should exit without stopping any guest.
