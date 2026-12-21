# Manager and the VM lifecycle

The daemon keeps VM state after the invoking shell exits. Use its events to distinguish a submitted operation from a completed one.

## Accept a request

[The XPC listener](../../Sources/Daemon/XPCService.swift) checks the caller and exposes the [shared service protocol](../../Sources/Shared/Protocol.swift). [Manager](../../Sources/Daemon/Manager.swift) dispatches decoded requests on the main actor. The operator account authorizes commands. The service account needs access to the library.

## Create and publish

[Installation](../../Sources/Daemon/Manager+Installation.swift) reserves a destination and stages a restore or clone. [Guest preparation](../../Sources/Daemon/GuestPreparation.swift) identifies the Data volume for optional offline writes. Check [install job tests](../../Tests/Daemon/InstallJobTests.swift) when changing cancellation or cleanup.

## Stop before changing disks

[Lifecycle operations](../../Sources/Daemon/Manager+Lifecycle.swift) coordinate the [runtime](Virtualization.md). A shutdown request can leave a confirmation dialog open. Wait for a stopped state before calling [snapshot operations](../../Sources/Daemon/Manager+Snapshots.swift) or changing [placement](../../Sources/Daemon/Manager+Placement.swift). See [shutdown handling](../Guides/Lifecycle.md) and [daemon tests](../../Tests/Daemon/DaemonTests.swift).
