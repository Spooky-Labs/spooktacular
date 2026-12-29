# Swift implementation

Trace a command from the operator’s shell into a running guest. Each link below follows a decision you can inspect in source or exercise in a test.

## Who owns each operation?

The CLI owns operator input, local files and output. The service authenticates the request and owns the VM. A first-boot script runs inside the guest. The [architecture walkthrough](Overview.md) shows where those responsibilities meet.

1. [Spook command tree](Spook.md) defines what users can type.
2. [Argument parsing](ArgumentParser.md) maps tokens to typed options.
3. [CLI dispatch](CLI.md) validates the request, handles local work and contacts the service.
4. [Manager](Manager.md) coordinates installation, storage and runtime state.
5. [Virtualization](Virtualization.md) connects the guest’s platform, disks and network to the runtime.

For multi-host work, trace the [connector and registry paths](CLI.md#handle-remote-requests-and-images) in the CLI. The [Server testing guide](../Testing/ServerTesting.md) distinguishes simulated launches from checks on a real Mac.

## Trace a failure

If help and behavior disagree, compare the [command reference](../Reference/Commands.md) with the parser. If the daemon rejects a request, compare the client and service versions, then inspect [the shared protocol](../../Sources/Shared/Protocol.swift). For lifecycle races, follow [the concurrency guide](SwiftConcurrency.md). For a guest script that never reported success, start with [guest access](../Guides/GuestAccess.md).
