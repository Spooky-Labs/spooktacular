# CLI dispatch

Follow `spook create dev --user-data ./setup.sh` from a local file to a stopped macOS VM.

## Parse and dispatch

[The entry point](../../Sources/CLI/main.swift) separates the installed writer invocation from normal commands. [CLI.swift](../../Sources/CLI/CLI.swift) dispatches [parsed arguments](ArgumentParser.md), handles diagnostics and schedules asynchronous work. [Create.swift](../../Sources/CLI/Commands/Create.swift) assembles the requested machine settings.

## Stage guest files

The CLI validates the operator’s [script and public keys](../../Sources/CLI/Guest/GuestFiles.swift). The [XPC client](../../Sources/CLI/XPCClient.swift) communicates with the signed daemon. When the daemon has prepared the guest volume, the [writer](../../Sources/CLI/Guest/UserData.swift) installs the requested files while the guest is stopped. The [launch job](../../Sources/CLI/Guest/GuestLaunchJob.swift) runs later, inside macOS.

## Handle remote requests and images

[Connect](../../Sources/CLI/Commands/Connect.swift) runs as the operator. [Profile](../../Sources/CLI/Connect/Profile.swift) defines the approved workloads and [ConnectRuntime](../../Sources/CLI/Connect/ConnectRuntime.swift) translates a workload into local daemon requests. The [Desktop client](../Guides/Desktop.md) can only reach these Macs through Server.

[OCIImage](../../Sources/CLI/Registry/OCIImage.swift) handles [registry transfers](../Guides/Registry.md). The operator pulls and approves the template before offering a launch profile. [OCILayerCache](../../Sources/CLI/Registry/OCILayerCache.swift) manages reusable chunks separately from the daemon’s imported templates.

## Check the result

Use [user-data tests](../../Tests/CLI/UserDataTests.swift) for payload and file rules and [workflow tests](../../Tests/CLI/WorkflowTests.swift) for command behavior. Follow [Manager](Manager.md) for service state. Successful creation alone tells you nothing about the outcome of the guest script.
