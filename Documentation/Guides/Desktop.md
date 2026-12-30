# Use Spooktacular Desktop

Find a VM, inspect the Mac running it and decide whether the host has room for another guest. Start with the demo or connect to a private Server with a viewer token.

## Install the Mac beta

[Download Spooktacular Desktop](https://spooktacular.io/desktop/) on an Apple Silicon Mac running macOS 27 or later. The download is a signed and notarized disk image. You can try the demo without the CLI, Xcode or a server. This beta is distributed directly for macOS. There is no iPhone or iPad download yet.

1. For an integrity check, save the DMG and its matching SHA-256 file in the same folder. Run `shasum -a 256 -c` followed by the checksum filename there. Stop if the result is anything other than `OK`.
2. Quit any running copy of Desktop. Open the DMG. Drag **Spooktacular Desktop** on the left to **Applications** on the right. If you’re updating, choose **Replace** when Finder asks.
3. Wait for the copy to finish, eject the disk image and open **Spooktacular Desktop** from Applications. Choose **Spooktacular Desktop → About Spooktacular Desktop** to check the version. Beta 5 is version 1.0, build 5.

Updates are manual. Saved server connections use the same Keychain entry across updates. Check the [beta notes and testing checklist](https://github.com/Spooky-Labs/spooktacular/releases?q=desktop-v) for compatibility.

## Open the demo

1. Open **Virtual Machines** and select **pi-workspace**. Choose **cedar** to inspect the physical host. Go back to see the same filter and list.
2. In **Macs**, open **cedar** and pause scheduling. Its running guest stays up. Resume scheduling when you finish, or choose **Reset Demo**.

On first launch, the demo has four Macs with five registered VMs. Four guests are running and one is stopped. **spruce** is online with scheduling paused. One of its slots is in use and one is held. Across the four Macs, three macOS slots are free. Demo commands stay local. To preview real placement, connect as an operator.

## Connect to a server

Ask the administrator for a [Desktop endpoint and device token](Server.md#enable-desktop-access). Start with a viewer token. Use the hostname on the certificate and a certificate chain your Mac trusts. For an internal certificate authority, ask your administrator to verify and deploy its public root through your organization’s normal trust process. Desktop has no custom CA picker.

Check Server compatibility before upgrading. Server v0.3.0 uses gRPC over HTTP/2 and TLS for inventory, commands and launches. Older Desktop REST clients cannot connect.

1. Join the private network or VPN. Choose **Add Server** in the sidebar.
2. Enter the Desktop origin, such as `https://control.example.org:9443`, and the 64-character token. Use the port for Desktop. The Mac connector uses a different listener.
3. Choose **Connect**. Approve Local Network access if the device asks. Expand the server and choose **Macs** or **Virtual Machines**. Repeat with separate tokens for other servers.

A viewer sees all hosts and guests reporting to that server. Operator access adds scheduling controls, approved starts, eligible stops and [group launches](LaunchTemplates.md). Tokens use the device Keychain. Quit and reopen Desktop to verify the connection returns.

## Read capacity and activity

- **Macs** counts hosts. A paused Mac can be online. Pausing blocks new assignments while existing VMs keep running.
- **Virtual Machines** includes stopped guests. A guest’s configured memory differs from what the host is using. Select the host to inspect activity across the whole Mac.
- **macOS slots** shows how many of the two slots per Mac are in use, held or free. A free slot alone cannot guarantee a launch. Server also checks reservations, profiles, Linux guests and hardware limits.
- **Out of date** means the app lacks a current report. It hides available capacity until fresh data arrives. Check the connector before assuming the host is down.

Macs normally report every five seconds. Opening one requests reports about once a second. Rates need two readings. Charts cover up to five minutes while the app is active. Memory pressure may show **No event yet**. Thermal state is the system’s assessment, without a temperature reading.

## Compare Macs and VMs

On Mac, choose **View → Show Table**. Sort by free slots or disk space, then select Macs with Shift or Command. **Launch VMs…** opens a template for review with those hosts selected. Check the placement before confirming. Press Space or Option-Command-0 to inspect a row. In Virtual Machines, select the Mac name to open the host.

## Inspect a screen when needed

Headless workloads need no screen sharing. To diagnose a graphical session, an administrator can enable `"ScreenPreviews": true` in Server’s `Desktop` configuration. Sign in as an operator, turn on **Show Screen Previews** and choose **Pair Screen Preview** on a Mac or a running macOS VM.

Open Desktop on the Mac or inside the guest. Choose **File → Share a Screen Preview**, enter the endpoint and single-use code, confirm the target and select one window with the macOS picker. Every operator on that server can see the refreshed still images. Keep secrets out of view. Hiding previews in your window leaves sharing active. Stop sharing at the source when finished.

## Share network and EC2 details

Both options start off. Open a VM to see its network mode and adapter state. Dual guests show both addresses. A private guest links to peers in its group on the same Mac. For restricted guests, compare sent and received bytes, policy denials and I/O errors since boot. A listening port means the Mac bound the port. Check the application separately.

Launch previews show the approved mode and any private group or traffic policy even when network inventory is off. All authorized viewers can read enabled fields. As the Mac operator, edit `inventory.json` in the enrollment directory, normally `~/.spook-server/`. Restart the connector when the Mac is idle. This example shares network information alone.

```json
{"network":true,"ec2":false}
```

On an EC2 Mac, enable `ec2` to include instance details through IMDSv2. Enable both options to share network identifiers as well. A guest reservation can repeat on another Mac. Match the VM to its host before checking [guest connectivity](GuestAccess.md).

## Recover a connection

Refresh the selected server with Command-R on Mac or pull to refresh. Inactive windows stop watching when the last window becomes inactive. If a stream is silent for 15 seconds, the app marks readings out of date and reconnects. If access is denied, it clears the affected inventory. Check the Desktop port, certificate trust, HTTP/2 and token with the administrator.

Use the server icon or Command-K to replace a token or choose **Forget Server**. Forgetting the last server returns you to the demo. Ask the administrator to revoke the old token on Server as well.

## Privacy

Desktop keeps each server address and token in the device Keychain. Credentials do not sync through iCloud. Inventory and charts stay in memory. The app includes no advertising, tracking or third-party analytics.

Only connect to servers you trust. Each server receives its own token, requests for detailed host readings and any commands you confirm. Previewing a launch sends the current template, including scripts and selected hosts, to that server. Keep secrets out of templates. Ask the operator about access logs and retention policies.

[Report a problem](https://github.com/Spooky-Labs/spooktacular/issues/new/choose) with your build, OS version and steps to reproduce. Remove tokens, addresses, names and scripts. [Report security issues privately](https://github.com/Spooky-Labs/spooktacular/security/advisories/new).
