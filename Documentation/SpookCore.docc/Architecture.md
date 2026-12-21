# Follow a command from the shell to a VM

Prepare a stopped guest, boot it with Apple’s Virtualization framework and decide whether to open a remote session.

## Overview

@Image(source: "Control.png", alt: "The CLI sends spook run dev to spookd over local XPC. The service starts the VM and holds it after the shell prompt returns.")

The host controls the VM over local XPC. Creating a disk, starting a VM and running a command inside it are separate operations.

### 1. Parse the command

For `spook create dev --user-data ./setup.sh --no-remote-login`, the CLI validates a local Bash file. It sends a `create` request with the requested settings and keeps the file contents in the operator’s process. Add `--ssh-key ~/.ssh/id_ed25519.pub --offline-keys` **in place of** `--no-remote-login` to stage a public key as well.

### 2. Cross the process boundary

The CLI opens the launchd Mach service and requires the daemon's signing identity. ``Service`` checks the effective user ID, sets the client signing requirement, and exports ``SpookService``. One encoded request produces one encoded ``Response``. Large input images cross as open file handles.

``Service/perform(_:image:reply:)`` decodes the message and hands it to ``Manager/handle(_:image:)`` on the main actor. The CLI can exit after a successful start because the daemon retains the running VM.

### 3. Write optional files while the guest is stopped

For a fresh restore or an unbooted macOS template, the service reserves the name, attaches the disk and matches its APFS System and Data volumes. It mounts Data privately and calls back on the authenticated connection. The CLI verifies its installed writer, requests sudo authorization and supplies the payload through an anonymous file descriptor. The writer checks the device again and creates files at fixed guest paths. The service ejects the disk before registering the VM.

- `--user-data` installs a Bash file and a one-shot guest LaunchDaemon. Only the guest executes the script.
- `--offline-keys` installs root-owned public keys and an OpenSSH configuration file. The guest reads those keys directly. The private key stays on the host.

Either can be used alone. Without either option the offline writer stays out of the creation path. See <doc:AWS> for unattended authorization and <doc:GuestAccess> for SSH host verification.

### 4. Start the VM

For `spook run dev`, ``Spook/Run`` describes the arguments and ``CLI/run(_:)`` selects the operation. The CLI checks whether first boot needs a guest password. The service starts the VM with the requested account and Remote Login settings. Inside macOS, the launch job waits for the account and its home directory before invoking Bash as root. Startup can return before the script finishes.

#### Hardware and networking

``Hardware/makeVM(_:)`` combines platform identity, storage, and networking. Each machine has a dedicated shared-mode vmnet network with a DHCP reservation.

With the [default vmnet configuration](https://developer.apple.com/documentation/vmnet/vmnet_network_configuration_create(_:_:)), the system chooses a private /24. The host can read the subnet after creating the network. Spooktacular needs the guest’s address earlier to [reserve it for the guest’s MAC address](https://developer.apple.com/documentation/vmnet/vmnet_network_configuration_add_dhcp_reservation(_:_:_:)) and keep `spook ip` stable across starts.

When creating a machine, ``Network/routes()`` reads the host’s IPv4 routes through Darwin’s `sysctl` API. The allocator skips overlapping destinations, including specific VPN routes, and subnets assigned to stopped guests. It ignores the default route and `/1` split defaults. For example, on `192.168.64.0/24`, the service gives vmnet the host gateway `192.168.64.1` and reserves `192.168.64.10` for the guest. If vmnet refuses the network, check the reported prefix, the vmnet entitlement and competing networks.

> Important: Separate network reservations are not a firewall. Verify the host routing and filtering policy before running mutually untrusted guests.

### 5. Observe the guest

Use `spook ps` and `spook inspect dev` for VM state. When Remote Login is disabled, arrange for the script to report completion or inspect its exit code in the guest. The remaining checks require SSH.

For a plain `spook wait dev` or `run --wait`, the CLI asks `spookd` to read the SSH greeting. The service uses port 22 at the running VM’s reserved address. It rejects a result if that boot ended during the check. Each request allows up to ten seconds of probing. The CLI can request another check within its wait budget.

An explicit Local Network denial from the daemon lets the CLI try the same greeting parser in the operator’s session. The daemon supplies a per-boot identifier. The CLI checks it against a fresh inspection before accepting the result or retrying. A different boot invalidates the result even if the VM still has the same address.

The operator’s OpenSSH client handles host trust, authentication and remote commands. The greeting request carries no login credentials. See <doc:GuestAccess> for credential handling and <doc:Lifecycle> for asynchronous shutdown.

For `spook stats --guest`, ``CLI/sendAsync(_:deadline:)`` obtains a snapshot from the service. ``GuestReading/collect(_:includeUsage:probe:)`` reads up to two running guests concurrently over OpenSSH and preserves the order of the snapshot. A failed probe affects one row.

### 6. Verify a change

Change the argument declarations and their documentation together. Use the Swift Testing fixtures to exercise the CLI and an anonymous XPC listener. Run `swift test` and `bundle exec fastlane mac docc` from the checkout. Reserve live tests for disposable guests on a signed installation.
