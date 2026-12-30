# Test Spooktacular Server

Use the [public Server image](../Guides/Server.md) with the matching CLI and Desktop beta. To test a standalone Mac, use the [EC2 Mac release checklist](EC2Retest.md).

## Test the public downloads

1. Pull Server without a registry login and check its digest. On a trusted test network, configure a viewer, start the container and [enroll one Mac](../Guides/Server.md#verify-the-connection). Keep launch profiles disabled.
2. On a Mac with a graphical session, [install Desktop](../Guides/Desktop.md#install-the-mac-beta) and open it from Applications. On a first install, try the offline demo. For a live check, use a Mac that trusts the server certificate and can reach the Desktop port. Respond to any Local Network prompt and connect with the viewer token. Compare the Mac and its guests with `spook ps -a`. The viewer must have no launch or stop controls.
3. Quit and reopen Desktop. Confirm the connection returns. Revoke the token on Server. Inventory should clear. Try a second token to confirm only the revoked connection lost access.
4. Interrupt the test Mac’s foreground connector. Confirm stale inventory stops contributing capacity. Reconnect and wait for fresh reports.
5. If testing scheduling, use an isolated server and [test a launch file](#test-a-launch-file) with a separate operator token and disposable guests. Stop test workloads before stopping Server.

Running the server and seeing a connected Mac verifies host enrollment. Record Desktop login, inventory and revocation separately. Mark those checks as untested if you only have shell access.

## Run the local suite

The source-based integration commands below are for contributors with access to the private Server checkout. Users of the public image can skip to [Desktop inventory](#check-inventory-in-desktop).

Use an Apple Silicon Mac with macOS 27 or later, Xcode and Swift 6.2 or later. Install Go 1.27.5, Buf, protoc, protoc-gen-go v1.36.11, protoc-gen-go-grpc v1.6.2, OpenSSL 3 or later, jq, curl, Python 3 and PostgreSQL command-line tools. Run as a regular user. The first build needs internet access to fetch dependencies.

In the parent directory of the matching `spooktacular` checkout, clone the server repository and enter its root directory. If the CLI checkout is elsewhere, export `SPOOK_CHECKOUT` with its absolute path first. It contains `go.mod`, `Package.swift` and `test/check.sh`. Keep this working directory for the examples below.

```shell
git clone --branch v0.3.0 https://github.com/Spooky-Labs/spooktacular-server.git
cd spooktacular-server
command -v swift go buf protoc protoc-gen-go protoc-gen-go-grpc openssl jq curl python3 initdb pg_ctl
openssl version
sh test/check.sh
```

The suite starts a temporary PostgreSQL database on a private Unix socket. The suite exercises the CLI’s mutual TLS stream against the Go server on loopback. The Swift test target simulates the local daemon and guest so you can test start and stop without a GitHub App, AWS account or Kubernetes cluster.

After the first successful build, repeat just the connection and guest test with the following command.

```shell
sh test/integration.sh
```

Look for all four confirmations and a zero exit status.

```text
Authenticated inventory received
Drain confirmed
Simulated persistent VM lifecycle confirmed
Revocation and reconnect confirmed
```

The server receives inventory, pauses new assignments and resumes them, then starts and stops the simulated VM. Removing the test certificate pin disconnects the Mac. Restoring the pin lets it reconnect. The script stops both processes and removes the temporary credentials on exit.

## Test a disposable job

With the server checkout that includes the jobs preview, run the following after the local suite.

```shell
sh test/jobs.sh
```

This test submits a Bash job over MCP, checks that the host prepares a separate read-only share and sends a simulated guest result over HTTPS. It then checks the exit code and confirms the disposable VM was removed from inventory. Look for `Job, report and disposal verified with a simulated guest`.

Job profiles, GitHub runner profiles and launch profiles with user data require a read-only directory share. Use a test Mac where the service runs as the registered operator. On a host with separate accounts, leave those profiles out and test inventory or a persistent agent instead.

For a live test, follow `JOBS.md` in the server checkout. It requires matching signed builds of the CLI and daemon with instance checks. Start with the offline Mac identity example before trying agent downloads. Confirm the job succeeded and the VM ended. A successful boot alone tells you nothing about the script’s exit status.

## Read inventory from an installed Mac

This optional check requires matching signed v0.11.1 builds of the CLI and daemon. It uses `/usr/local/bin/spook`. Run it as the registered operator of the installed service. If the service is offline, follow [Installation](../Guides/Installation.md) before continuing.

```shell
/usr/local/bin/spook service status
/usr/local/bin/spook ps -a
sh test/integration.sh --inventory
```

Expect inventory, drain and reconnect confirmations. The simulated lifecycle line disappears. Drain applies only to the temporary connection. The test reads service status and VM inventory without starting, stopping or deleting guests.

## Connect an enrolled Mac

Follow [Set up Server](../Guides/Server.md) to enroll the Mac. As the registered operator, keep `host.pem`, `host.key` and `ca.pem` in `~/.spook-server`. Use mode 0700 for the directory and 0600 for the key. Verify the host certificate fingerprint independently before pinning it on the server. Leave out `profiles.json` for the first test. The server can receive inventory and request drain, but it cannot start a VM.

Replace the example origin with the HTTPS endpoint on your private network. Keep this terminal open.

```shell
spook connect https://control.example.org:7443
```

In another terminal, run `spook connect status --json`. Check for an active connection and a recent endpoint, then confirm the host appears in server inventory. The CLI opens an outbound mutual TLS stream and uses the same authenticated XPC connection to `spookd` as local VM commands. You manage guest SSH separately.

### Check inventory in Desktop

Use the [compatible releases](../Guides/Server.md#choose-a-starting-point). Upgrade Desktop and Server together. All Desktop calls now use gRPC over HTTP/2 and TLS on the existing Desktop port. The Desktop REST endpoints have been removed. The Mac’s separate mutual TLS connection stays on the host port.

Follow the [Desktop listener setup](../Guides/Server.md#enable-desktop-access) and [connect Desktop](../Guides/Desktop.md) with a viewer token. Check that `Watch` supplies inventory and the app offers no operator actions.

On a test Mac, start with no `inventory.json` in the enrollment directory. Open the Mac in Desktop. Confirm that hardware and load appear and network sharing is off. All enrolled viewers can read the shared fields. Watch for updates about once a second without refreshing. Return to the gallery and check that reports settle back to five seconds when nobody else has that Mac open.

After two connector reports, check CPU, memory, disk activity and thermal state against the physical Mac. Compare CPU usage with 100% minus Idle in Activity Monitor over a similar interval. Memory pressure can show **No event yet** until macOS reports a change. Check that charts appear after two valid readings. Disconnect the test connector and confirm that old readings no longer appear live.

After active work finishes, stop the test connector. Add `inventory.json` alongside `host.pem` with `{"network":true,"ec2":false}`. Restart and compare host addresses with `ifconfig`. On a Mac with active Ethernet or Wi-Fi, look for receive and send rates after two reports. Check guest reservations separately from actual reachability.

On an EC2 Mac with IMDSv2 available, try `{"network":false,"ec2":true}` and restart. Compare instance ID, AMI and Availability Zone with the EC2 console. Check that addresses and network interfaces remain hidden. Enable both options and restart to verify the interface, subnet, VPC and security group IDs. Restore the original settings and restart after testing. Keep identifying details out of public reports.

### Verify startup at boot

Press Control-C in the foreground terminal. Run these commands as the registered operator. The installer requests administrator access to register the launchd job. The job runs under the operator account.

```shell
spook connect install https://control.example.org:7443
spook connect status
```

On a disposable host, reboot when idle. Confirm the server receives fresh inventory before opening a login session. Check status again after logging in. To remove automatic startup, drain the host, wait for work to finish, then run `spook connect uninstall`. Confirm startup is absent with `spook connect status`. Enrollment and local assignment history remain on the Mac. Revoke the pin separately when retiring a host.

## Diagnose a failed check

- **Missing command.** Check that every tool in the first command resolves in the same shell. If `openssl version` reports LibreSSL, put OpenSSL 3 or later first on your PATH.
- **Missing server or test bundle.** Run the full suite from the server checkout. The shorter checks reuse the binaries it builds.
- **Unknown connect command.** Check `command -v spook` and confirm you installed both binaries from the same build.
- **No inventory.** For an installed-service check, confirm that the operator can run `spook service status --json` and `spook ps -a --json`. For the simulation, check the test output for a failed build or certificate error.
- **No reconnect.** Keep certificate verification enabled. Check the Mac's clock and rerun the short test with fresh temporary credentials.

## Plan a live pilot

Record the installed CLI and daemon versions, CLI commit and server commit separately. Run the [single-host checks](EC2Retest.md) first. A simulated start says nothing about guest provisioning or runner registration on the target Mac.

Use the enrollment and profile examples in the server README. The Virtual Kubelet provider has its own private checkout at `Spooky-Labs/spooktacular-kubelet`. Start with one isolated Mac, a private network, a dedicated test database and a single available guest slot. Keep the certificate authority key offline. Verify the host certificate fingerprint before enrolling it. Use separate trials for each integration.

- **EC2 Mac.** Follow [Deploy on AWS EC2 Mac](../Guides/AWS.md) and start with the default library on the root volume. Record the initial inventory. Create a disposable clone from an unbooted template, confirm its UUID differs from the source, then discard only the clone. Verify the template and other guests remain intact.
- **GitHub Actions.** Restrict the runner group to a trusted private test repository. Keep the GitHub App key on the server. Dispatch one manual workflow with `permissions: {}`, the test scale set name as `runs-on`, and a single `sw_vers` step. Confirm one just-in-time registration, one completed job and removal of the runner and disposable VM.
- **Virtual Kubelet.** Use a dedicated test cluster. Submit one Pod matching the approved VM profile. Verify that its reservation matches the guest UUID before deleting the Pod. Confirm the guest disappears from inventory. The image selects a profile. Spooktacular Server does not pull or run a container image on the Mac.

If the connection drops during a launch, check the guest and any runner registration before retrying. Stopping Spooktacular Server leaves running guests in place. After the trial, revoke test access and review any remaining cloud resources.

## Report a failure

Include the product versions, macOS and tool versions, test mode, last successful step and a redacted error message. Distinguish a simulation from a live guest. Omit keys, enrollment files, runner configuration, host identifiers and raw logs. Report suspected vulnerabilities through the [private security channel](https://github.com/Spooky-Labs/spooktacular/security/policy).


## Verify guest networking

Use Server v0.3.0, Desktop Beta 5 and the v0.11.1 CLI and daemon. Create disposable guests in an isolated lab. See [guest networking](../Guides/GuestAccess.md#choose-a-guest-network) and [launch profiles](../Guides/LaunchTemplates.md#match-the-network-to-the-profile).

1. Record a shared VM's MAC and reservation before upgrading. Check both after reboot and after restoring its snapshot. An unchanged launch file should still preview shared NAT.
2. Request `none` on a matching profile. Confirm there is no active Ethernet link, lease or usable route. If the guest lists an interface such as `en0`, record its link status and check reachability to a known working endpoint. An interface name alone is inconclusive. On the Mac, `spook ip NAME` should exit 3. A preview against a legacy connector or a shared-only profile must refuse the request and queue nothing.
3. Request `host-only`. Verify the reservation and connect to a controlled service on the Mac. Check DNS and IPv4 and IPv6 reachability against test destinations on and off the subnet. Record the host’s firewall, routes and VPN state.
4. On one Mac, create two local `private` peers before boot. Verify distinct leases, traffic in both directions, refusal of another join while active and removal of the live network after both stop. Repeat with a separate group to check address allocation.
5. Verify Desktop hides guest network details with reporting off. Turn reporting on and compare attachment state and addresses with `spook network list`. Change an approved profile and restart the idle connector. Confirmation of an old preview should fail.
6. In both YAML and TOML, try an unsupported network mode, then add an unknown field to a valid network. Each preview must report an error, return no placements and queue no work. Check that the server never substitutes shared NAT.
7. Launch a `dual` guest on library storage. Check both DHCP leases, distinct MAC addresses, host access on the management subnet and a default route through the shared adapter. Stop it and confirm a second guest cannot claim either subnet. Change the first guest to `none` and retry.
8. For `restricted`, start with an empty allowlist and loopback TCP and UDP listeners. Test a specific approved public destination and compare denied traffic counters against an unapproved port. Check that a port conflict prevents startup and that stopping a VM releases its listeners. Repeat with the host firewall and VPN settings used in deployment.
9. Launch two guests in one managed `private` group. Confirm the preview keeps them on one Mac or refuses the entire plan. Test peer connectivity after each starts. Launches in separate requests have no cross-host guarantee.
10. To test a private service, approve one loopback TCP service with `tunnel` enabled. Connect through the Server forwarder, verify the guest’s TLS identity and make a request. Check that a wrong instance ID, an unknown service and a drained Mac all fail. Stop the VM and verify the stream closes.

Stop and remove only the guests you created. Restore the original sharing settings and profiles.

### Verify the limits of a restricted network

Use two listening guest services. Declare only one. From the Mac, test the forwarder and the guest address on the declared port. Both paths can reach that service. Direct traffic to the undeclared port must fail. Verify the guest cannot initiate a new connection to a listener on the Mac. Use a shared control VM on the same host to confirm each test destination is reachable. If the control cannot reach an IPv6 destination, record the IPv6 check as inconclusive.

On a stopped test VM with a fixed address ending in `.42`, switch between shared, host-only and restricted modes. Supply a policy for restricted mode. Confirm the address remains unchanged, then replace it explicitly. Verify that dedicated storage is rejected during both preview and creation for restricted, private and dual networks. Set a transport to `icmp` in a disposable policy. Expect a usage error with exit status 2 and the affected field.

## Test a launch file

Use the same Desktop beta and Server versions as the inventory check. Connect Desktop with an operator token and follow the [launch template guide](../Guides/LaunchTemplates.md) with test-only templates. Confirm the source UUID and disk size independently on each Mac.

For a simulated check, run `sh test/integration.sh --launch` from the v0.3.0 server checkout after the local suite. It exercises gRPC preview, launch, progress and exact-instance stop with temporary credentials. The simulated guests cover macOS YAML and Linux TOML launches.

From the same checkout, run `sh test/cluster.sh yaml` and `sh test/cluster.sh toml` for a four-Mac simulation with PostgreSQL and the Desktop client code. These checks require the matching Desktop checkout alongside Server. They test placement and replay after restart without creating guests.

- Preview a mixed YAML file, then its TOML equivalent. Check that no VM starts. Confirm a macOS VM fills a Mac with one active VM before using an empty Mac. Verify Linux can still fit when both macOS slots are occupied.
- Drain a planned target before confirmation. Check that changed placement requires review and no partial launch is queued. Repeat with an oversized request and a script on a profile without permission.
- Confirm one valid file. Keep the launch review open and check that each workload’s status updates. Check VM counts, OS, CPU, RAM, disk and host assignments in inventory. Verify any script marker inside the guest. Stop only the test clones and verify their shares disappear. The source templates must remain unchanged.
