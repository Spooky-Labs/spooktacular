# Use Spooktacular Desktop

Find a VM, inspect the Mac running it and decide whether the host has room for another guest. Start with the demo or connect to a private Server with a viewer token.

## Open the demo

Desktop v1.0.0-beta.2 is a private source preview for Mac, iPad and iPhone. Preview members can open the [Desktop source](https://github.com/Spooky-Labs/spooktacular-desktop/tree/v1.0.0-beta.2). The public Mac installer contains the command-line tools and service only.

1. Open `Spooktacular Desktop.xcodeproj` in Xcode 27.3. Select the **Spooktacular Desktop** scheme.
2. Choose My Mac on macOS 27 or later, or an iOS or iPadOS 27 simulator. Press Command-R.
3. Open **Virtual Machines** and select **pi-workspace**. Choose **cedar** to inspect the physical host. Go back to see the same filter and list.
4. In **Macs**, open **cedar** and pause scheduling. Its running guest stays up. Resume scheduling when you finish, or choose **Reset Demo**.

On first launch, the demo has four Macs with five registered VMs. Four guests are running and one is stopped. **spruce** is online with scheduling paused. One of its slots is in use and one is held. Across the four Macs, three macOS slots are free. Demo commands stay local. To preview real placement, connect as an operator.

## Connect to a server

Ask the administrator for a [Desktop endpoint and device token](Server.md#enable-desktop-access). Upgrade Server and Desktop together. Server v0.2.0 uses gRPC over HTTP/2 and TLS for inventory, commands and launches. Older Desktop REST clients cannot connect.

1. Join the private network or VPN. Choose **Add Server** in the sidebar.
2. Enter the Desktop origin, such as `https://control.example.org:9443`, and the 64-character token. Use the port for Desktop. The Mac connector uses a different listener.
3. Choose **Connect**. Approve Local Network access if the device asks. Expand the server and choose **Macs** or **Virtual Machines**. Repeat with separate tokens for other servers.

A viewer sees all hosts and guests reporting to that server. Operator access adds scheduling controls, approved starts, eligible stops and [group launches](LaunchTemplates.md). Tokens use the device Keychain. A Mac debug build without the Keychain entitlement indicates when a token lasts only for the current session.

## Read capacity and activity

- **Macs** counts hosts. A paused Mac can be online. Pausing blocks new assignments while existing VMs keep running.
- **Virtual Machines** includes stopped guests. A guest’s configured memory differs from what the host is using. Select the host to inspect activity across the whole Mac.
- **macOS slots** shows how many of the two slots per Mac are in use, held or free. A free slot alone cannot guarantee a launch. Server also checks reservations, profiles, Linux guests and hardware limits.
- **Out of date** means the app lacks a current report. It hides available capacity until fresh data arrives. Check the connector before assuming the host is down.

Macs normally report every five seconds. Opening one requests reports about once a second. Rates need two readings. Charts cover up to five minutes while the app is active. Memory pressure may show **No event yet**. Thermal state is the system’s assessment, without a temperature reading.

## Share network and EC2 details

Both options start off. All authorized viewers can read enabled fields. As the Mac operator, edit `inventory.json` in the enrollment directory, normally `~/.spook-server/`. Restart the connector when the Mac is idle. This example shares network information alone.

```json
{"network":true,"ec2":false}
```

On an EC2 Mac, enable `ec2` to include instance details through IMDSv2. Enable both options to share network identifiers as well. A guest reservation can repeat on another Mac. Match the VM to its host before checking [guest connectivity](GuestAccess.md).

## Recover a connection

Refresh the selected server with Command-R on Mac or pull to refresh. Inactive windows stop watching when the last window becomes inactive. If a stream is silent for 15 seconds, the app marks readings out of date and reconnects. If access is denied, it clears the affected inventory. Check the Desktop port, certificate trust, HTTP/2 and token with the administrator.

Use the server icon or Command-K to replace a token or choose **Forget Server**. Forgetting the last server returns you to the demo. Ask the administrator to revoke the old token on Server as well.
