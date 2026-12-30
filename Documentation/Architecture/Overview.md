# Follow a command from the shell to a VM

Prepare a stopped guest, boot it with Apple’s Virtualization framework and decide whether to open a remote session.

![The CLI sends spook run dev to spookd over local XPC. The service starts the VM and holds it after the shell prompt returns.](../Assets/run.svg)

The host controls the VM over local XPC. Creating a disk, starting a VM and running a command inside it are separate operations.

## 1. Parse the command

For `spook create dev --user-data ./setup.sh --no-remote-login`, the CLI validates a local Bash file. It sends a `create` request with the requested settings and keeps the file contents in the operator’s process. Add `--ssh-key ~/.ssh/id_ed25519.pub --offline-keys` **in place of** `--no-remote-login` to stage a public key as well.

## 2. Cross the process boundary

The CLI opens the launchd Mach service and requires the daemon's signing identity. `Service` checks the effective user ID, sets the client signing requirement, and exports `SpookService`. One encoded request produces one encoded `Response`. Large input images cross as open file handles.

`Service.perform(_:image:reply:)` decodes the message and hands it to `Manager.handle(_:image:)` on the main actor. The CLI can exit after a successful start because the daemon retains the running VM.

## 3. Write optional files while the guest is stopped

For a fresh restore or an unbooted macOS template, the service reserves the name, attaches the disk and matches its APFS System and Data volumes. It mounts Data privately and calls back on the authenticated connection. The CLI verifies its installed writer, requests sudo authorization and supplies the payload through an anonymous file descriptor. The writer checks the device again and creates files at fixed guest paths. The service ejects the disk before registering the VM.

- `--user-data` installs a Bash file and a one-shot guest LaunchDaemon. Only the guest executes the script.
- `--offline-keys` installs root-owned public keys and an OpenSSH configuration file. The guest reads those keys directly. The private key stays on the host.

Either can be used alone. Without either option the offline writer stays out of the creation path. See [Deploy on AWS EC2 Mac](../Guides/AWS.md) for unattended authorization and [Connect from CI or an EC2 Mac](../Guides/GuestAccess.md) for SSH host verification.

## 4. Start the VM

For `spook run dev`, `Spook.Run` describes the arguments and `CLI.run(_:)` selects the operation. The CLI checks whether first boot needs a guest password. The service starts the VM with the requested account and Remote Login settings. Inside macOS, the launch job waits for the account and its home directory before invoking Bash as root. Startup can return before the script finishes.

### Hardware and networking

`Hardware.makeVM(_:)` combines platform identity, storage, and networking. By default, each machine has a dedicated shared-mode vmnet network with a DHCP reservation.

The [guest networking modes](../Guides/GuestAccess.md#choose-a-guest-network) change the attachments created at boot. Host-only networks use vmnet without NAT. A private group shares one of these networks among peers on a single Mac. Dual guests have a shared adapter and a separate host-only adapter. Offline guests have no Ethernet device. Restricted guests use a local policy to limit traffic over shared networking.

With the [default vmnet configuration](https://developer.apple.com/documentation/vmnet/vmnet_network_configuration_create(_:_:)), the system chooses a private /24. The host can read the subnet after creating the network. Spooktacular needs the guest’s address earlier to [reserve it for the guest’s MAC address](https://developer.apple.com/documentation/vmnet/vmnet_network_configuration_add_dhcp_reservation(_:_:_:)) and keep `spook ip` stable across starts.

When creating a machine, `Network.routes()` reads the host’s IPv4 routes through Darwin’s `sysctl` API. The allocator skips overlapping destinations, including specific VPN routes, and subnets assigned to stopped guests. It ignores the default route and `/1` split defaults. For example, on `192.168.64.0/24`, the service gives vmnet the host gateway `192.168.64.1` and reserves `192.168.64.10` for the guest. If vmnet refuses the network, check the reported prefix, the vmnet entitlement and competing networks.

Reservations alone provide no packet filtering. In restricted mode, a datagram socket connects the guest adapter to a relay inside `spookd`. The relay checks Ethernet frames in each direction before passing them to vmnet or the guest. Its rules cover IPv4 TCP and UDP traffic and the ARP and DHCP exchanges required for a lease. It discards unsupported traffic and counts denied packets. The relay runs in the daemon process. Treat its isolation as experimental and retain the host firewall.

A Mac administrator can approve a named TCP service for an operator launch. The connector checks the VM instance, profile and active loopback listener before opening a separate mutual TLS stream to Server. The application still needs to verify its peer. The management stream carries no guest service traffic.

## 5. Observe the guest

Use `spook ps` and `spook inspect dev` to check VM state. `spook stats` reads allocations and uptime through `CLI.sendAsync(_:)`. The CLI and service leave SSH, host trust and application readiness checks to you. An attached network and a listening host port do not establish guest readiness.

For remote access, use `spook ip dev` and your own SSH client. For automation, have the workload report completion to your CI system. A successful start only confirms the VM started. See [Connect from CI or an EC2 Mac](../Guides/GuestAccess.md) and [Stop and restart a guest safely](../Guides/Lifecycle.md).

The guest starts `--user-data` as root with `SPOOK_GUEST_USER` set to the initial login name. The [runner examples](../Guides/RunnerSetup.md) switch to that account before installing tools. A custom script controls its own privileges.

## How a cluster request reaches the same daemon

The optional [Server preview](../Guides/Server.md) uses two gRPC connections. Each enrolled Mac opens a mutual TLS stream to Server. [Desktop](../Guides/Desktop.md) watches Server with a device token on a separate listener. Inventory, commands, previews and launch progress all use gRPC. The host daemon continues to accept local XPC requests only.

For a [group launch](../Guides/LaunchTemplates.md), Server checks placement and reserves the group. Each connector checks its local profile and requests a clone pinned to the source instance. The daemon owns the guest after startup. Losing a Desktop window or server connection does not stop it. Check inventory before repeating a request.

## 6. Verify a change

See the [implementation guide](SpookCore.md) for the files and tests behind each step. Change the argument declarations and their documentation together. Use the Swift Testing fixtures to exercise the CLI and an anonymous XPC listener. Run `swift test` and `bundle exec ruby .github/scripts/check-docs.rb` from the checkout. Reserve live tests for disposable guests on a signed installation.
