# Follow a command from the shell to a VM

Start `dev` from a shell, then close the terminal. The background service on your Mac keeps the VM running.

## Overview

@Image(source: "Control.png", alt: "The spook client sends a request over an XPC connection that checks the signing identities of both processes. The daemon uses Virtualization for guest control. OpenSSH connects from the host directly to the guest over vmnet.")

The startup request stays on the host. A later `spook ssh dev` opens a separate connection directly to the guest.

### 1. Parse the command

For `spook run dev --wait`, ``Spook/Run`` describes the arguments and ``CLI/run(_:)`` selects the operation. The CLI inspects the machine before asking for a first-boot password. It creates a ``Request`` and passes it to ``CLI/send(_:image:deadline:script:)``.

### 2. Cross the process boundary

The CLI opens the launchd Mach service and requires the daemon's signing identity. ``Service`` checks the effective user ID, sets the client signing requirement, and exports ``SpookService``. One encoded request produces one encoded ``Response``. Large input images cross as open file handles.

``Service/perform(_:image:reply:)`` decodes the message and hands it to ``Manager/handle(_:image:)`` on the main actor. The CLI can exit after a successful start because the daemon retains the running VM.

For `spook stats --guest`, ``CLI/sendAsync(_:deadline:)`` suspends while the daemon returns a snapshot. Cancellation ends the local wait and invalidates that connection. Always check state before retrying an interrupted mutation.

``GuestReading/collect(_:includeUsage:probe:)`` reads up to two running guests concurrently over OpenSSH. Only the parent updates the result array, preserving the order of the snapshot. A probe failure affects one row. A cancelled sample produces no partial report.

#### First-boot scripts (development builds)

For `create --user-data`, the operator’s CLI reads the script and keeps it out of the XPC request. The service holds the new VM’s name while it attaches the unbooted disk and verifies which APFS Data volume belongs to the guest system. It asks the same CLI connection to stage the files. The CLI verifies its installed writer, obtains administrator authorization through sudo, and passes the script through an anonymous file descriptor.

The writer checks the mounted device and creates two files with fixed names inside the guest. The service ejects the image before it registers the VM. The host never runs the supplied script. On first boot the guest’s own launchd runs the job, which claims a directory before starting Bash. See <doc:AWS> for unattended setup and result handling.

### 3. Build the hardware

``Hardware/makeVM(_:)`` combines platform identity, storage, and networking. Each machine has a dedicated shared-mode vmnet network with a DHCP reservation.

With the [default vmnet configuration](https://developer.apple.com/documentation/vmnet/vmnet_network_configuration_create(_:_:)), the system chooses a private /24. The host can read the subnet after creating the network. Spooktacular needs the guest’s address earlier to [reserve it for the guest’s MAC address](https://developer.apple.com/documentation/vmnet/vmnet_network_configuration_add_dhcp_reservation(_:_:_:)) and keep `spook ip` stable across starts.

When creating a machine, ``Network/routes()`` reads the host’s IPv4 routes through Darwin’s `sysctl` API. The allocator skips overlapping destinations, including specific VPN routes, and subnets assigned to stopped guests. It ignores the default route and `/1` split defaults. For example, on `192.168.64.0/24`, the service gives vmnet the host gateway `192.168.64.1` and reserves `192.168.64.10` for the guest. If vmnet refuses the network, check the reported prefix, the vmnet entitlement and competing networks.

> Important: Separate network reservations are not a firewall. Verify the host routing and filtering policy before running mutually untrusted guests.

### 4. Observe the guest

For a plain `spook wait dev` or `run --wait`, the CLI asks `spookd` to read the SSH greeting. The service uses port 22 at the running VM’s reserved address. It rejects a result if that boot ended during the check. Each request allows up to ten seconds of probing. The CLI can request another check within its wait budget.

In v0.5.4, an explicit Local Network denial from the daemon lets the CLI try the same greeting parser in the operator’s session. The daemon supplies a per-boot identifier. The CLI checks it against a fresh inspection before accepting the result or retrying. A different boot invalidates the result even if the VM still has the same address.

The operator’s OpenSSH client handles host trust, authentication and remote commands. The greeting request carries no login credentials. See <doc:GuestAccess> for credential handling and <doc:Lifecycle> for asynchronous shutdown.

### 5. Verify a change

Change the argument declarations and their documentation together. Use the Swift Testing fixtures to exercise the CLI and an anonymous XPC listener. Run `swift test` and `bundle exec fastlane mac docc` from the checkout. Reserve live tests for disposable guests on a signed installation.
