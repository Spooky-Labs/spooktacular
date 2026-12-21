# ``SpookCore``

Run macOS VMs on Apple Silicon. Prepare a new guest with a Bash script or public key before it boots, then manage it from the host.

@Metadata {
    @DisplayName("Spooktacular")
}

@Image(source: "banner.png", alt: "Spooktacular by Spooky Labs. macOS VMs on Apple Silicon.")

## Overview

Use `spook` on the Mac that hosts your guests. The background service keeps each guest running after your terminal closes. For a first-boot script with Remote Login disabled, see <doc:GuestAccess>. For a headless host, see <doc:AWS>.

**For operators.** Follow <doc:Installation> to prepare your host, then run your first VM with <doc:GettingStarted> or try the <doc:FirstSession> tutorial. If a VM is running but a build cannot connect, follow <doc:GuestAccess>.

**For contributors.** Read <doc:Architecture>, then follow the symbol links into the implementation. SpookCore brings the two executables' sources together for documentation and testing. These internal Swift symbols describe how the tools work. The supported automation interface is the CLI.

> Note: This catalog follows the development checkout. Use `spook --version` and `spook help` to check the commands installed on your host.

## Topics

### Run and manage guests

- <doc:Installation>
- <doc:GettingStarted>
- <doc:Commands>
- <doc:Environments>
- <doc:GuestAccess>
- <doc:Lifecycle>
- <doc:Storage>
- <doc:IndependentStorage>
- <doc:AWS>
- <doc:Benchmarking>

### Development previews

- <doc:ServerTesting>

### Follow a command through the system

- <doc:Architecture>
- ``Spook``
- ``CommonOptions``
- ``CLI``
- ``Settings``
- ``SpookService``
- ``Service``
- ``Manager``

### Understand the wire format

- ``Request``
- ``Request/Command``
- ``Response``
- ``Failure``
- ``Machine``
- ``Guest``
- ``Account``
- ``Status``

### Configure a virtual machine

- ``GuestRuntime``
- ``GuestSession``
- ``Hardware``
- ``Network``
- ``Images``
- ``Disks``
- ``LibraryLocation``
- ``LibraryStorage``
- ``MachineFiles``
- ``GuestStorage``
- ``GuestVolumeReader``

### Access and observe a guest

- ``SSHGreeting``
- ``GuestShell``
- ``Remote``
- ``Activity``
- ``VMEvent``
- ``JobProgress``
- ``Sample``
- ``Usage``
- ``TerminalColors``
