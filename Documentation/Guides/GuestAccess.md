# Connect from CI or an EC2 Mac

Set up a guest on disk. Choose your own client and credentials for any subsequent connection.

## Install a public key before boot

On a fresh macOS restore or an unbooted macOS template, use `--offline-keys` to install a public key while the disk is mounted. The host operator needs sudo and access to the guest Data volume.

```shell
spook create worker --user builder --ssh-key ~/.ssh/id_ed25519.pub --offline-keys
spook run worker
```

Set the guest administrator password when prompted. macOS creates the account and enables Remote Login. The key is already on disk. A plain `run` returns after startup without sending the password over SSH, probing port 22 or waiting for a login. You can add `--user-data ./setup.sh` during creation to run a separate script as guest root.

Keep the private key on the host. The offline writer authorizes the public key in the guest. You still need to verify the guest’s identity when you connect.

Repeat `--ssh-key` for additional public keys, up to 64. The guest’s `/etc/ssh/sshd_config.d/50-spooktacular.conf` tells OpenSSH to look in both `~/.ssh/authorized_keys` and `/etc/ssh/spooktacular/authorized_keys/%u`, where `%u` expands to the login name. The guest reads the root-owned file directly. No key-copy job runs at boot.

To revoke access, remove the matching line from `/etc/ssh/spooktacular/authorized_keys/builder` as a guest administrator, substituting the actual login name. Check the home file for a separate grant. Test a new connection before closing your recovery session. Restoring an older snapshot can restore a key. Capture templates **before** adding offline keys. Spooktacular refuses to turn a VM created with this option into a template.

## Run a script with Remote Login off

If you only need a one-time setup task, put the commands in a trusted, nonempty UTF-8 Bash file of at most 1 MiB. Leave secrets out of it. Run these commands on the host.

```shell
cat > setup.sh <<'BASH'
#!/bin/bash
set -eu
/usr/bin/sw_vers > /private/var/tmp/build-os.txt
BASH
spook create build --user-data ./setup.sh --no-remote-login
spook run build
```

Authorize the host writer during creation. Set the guest password on first boot. The guest runs the script once as root after the account and home directory exist. Handle network retries in the script. Arrange for it to report success or failure to your system. See [Deploy on AWS EC2 Mac](AWS.md) for the exit-code file and recovery after interruption.

A guest administrator can inspect `/private/var/tmp/build-os.txt` and `/private/var/db/com.spooktacular.user-data/exit-code` inside the VM. A missing exit code means completion is unknown. Use a callback to your CI system if the guest has no interactive access. The connection checks below use `worker`, which has Remote Login enabled.

## Choose a guest network

Use the v0.11.1 CLI and daemon together. Check `spook service status` for available modes before creating a VM. Existing guests keep their reservations.

| What the guest needs | At creation | What to expect |
| --- | --- | --- |
| Internet access through the Mac | `--network shared` or omit the flag | Shared NAT and a reserved IPv4 address on a separate subnet. |
| Shared NAT and a separate management interface | `--network dual` | The second adapter is host-only and has its own MAC address and DHCP reservation. Local library only. |
| Explicit IPv4 destinations and guest ports | `--network restricted --network-policy policy.json` | The Mac filters packets between a virtual adapter and shared vmnet. Local library only. |
| Access to a service on the Mac | `--network host-only` | Local DHCP with vmnet NAT, DNS proxy and router advertisements disabled. The Mac is reachable. |
| Access to trusted peers on the same Mac | `--network private --network-group lab` | One host-mode network per group, with one reservation per member. Local library only. |
| No Ethernet adapter | `--network none` | No reservation. Prepare any required files before starting the guest. Shared folders and other devices still work independently. |

For a pair of local VMs, replace `pristine` with a stopped template you trust. Create both before starting either one. The first boot of a group sets up DHCP for all its current members. Stop all members before adding another VM.

```sh
spook create client --from pristine --network private --network-group lab
spook create service --from pristine --network private --network-group lab
spook network list
```

Choose the mode again when cloning a local template captured from a nonshared network. OCI images carry no network settings. A snapshot restore preserves the registered network. Use `spook network set worker --network host-only` to change a stopped, persistent library VM without snapshots. Clone the VM if its snapshots need to keep their network. On dedicated volumes choose shared, host-only or none.

Treat the Mac and members of a private group as trusted peers. Host-only and private networking do not enforce destination filters. Check the Mac’s forwarding, VPN and firewall rules before running sensitive workloads. Use shared networking for EC2 Mac workloads that require outbound access.

### Restrict a local guest

Use a disposable VM in a lab first. Save the following as `policy.json`. This example allows the Mac to reach a TCP service in the VM. An empty `allow` list denies new outbound connections.

```json
{
  "name": "agent",
  "allow": [],
  "services": [
    {"name": "mcp", "transport": "tcp", "hostPort": 9443, "guestPort": 8443}
  ]
}
```

```sh
spook create worker --from pristine --network restricted --network-policy policy.json
spook network list --json
```

Start the VM normally. Configure the guest to serve on its Ethernet address at port 8443. Use `127.0.0.1:9443` on the Mac. A listening port confirms the Mac reserved it. Check the application separately. A port conflict blocks startup. A service can use `udp` or `tcp`. Setting `bind` to a specific private IPv4 address on the Mac can expose the service to other machines. Protect it with application authentication and a host firewall.

Treat the Mac as trusted. Declaring a service allows connections from the Mac’s virtual gateway to the matching guest port and protocol. A process on the Mac can also connect directly to that port at the guest IP. The loopback bind limits where the forwarder listens. It cannot enforce exclusive access through that forwarder. Authenticate clients in the guest, and omit any service the Mac should not reach.

The `address` field also accepts canonical public IPv4 ranges such as `1.1.1.0/24`. Use the network address with all host bits clear. A range that covers even one blocked destination, such as a cloud metadata address, invalidates the policy. The guest cannot initiate a connection to the Mac’s own addresses. A CIDR grants every address in the range the same port access, so prefer one address when possible.

Each allow entry needs a public IPv4 `address`, a numeric `port`, and a `transport` of `tcp` or `udp`. Configure DNS in the guest and allow the resolver explicitly if needed. Restricted mode drops IPv6, IP fragments, host and private destinations, and link-local metadata traffic. It permits the ARP and DHCP traffic needed to obtain a lease. It does not inspect names, TLS or content. Check sent and received bytes, denied packets, I/O errors and listeners in JSON inventory. Counters reset at boot.

For shared, host-only or restricted networking, add `--network-address 192.168.90.42` to reserve a particular address. Each VM needs a free /24 within the allocator's pools. The address is a DHCP reservation. A guest with manual network settings may ignore it. When switching between these three modes, `spook network set` retains the reservation unless you specify a replacement. On v0.11.0, repeat the address explicitly to keep its last octet.

## Check VM state and connect independently

![Check VM state and the reserved address on the host, then use your own SSH client if needed.](../Assets/access.svg)

Run these commands on the host for the default shared `worker` example. The reserved address exists even if the guest is stopped. Wait for macOS to finish enabling Remote Login before connecting.

```sh
spook ps -a
spook ip worker
ssh -i ~/.ssh/id_ed25519 "builder@$(spook ip worker)"
```

Use your own SSH configuration, private keys and host trust records. Verify the guest fingerprint through an independent trusted channel before accepting it. A recycled IP address can belong to a new VM. Investigate any change in the host key before reconnecting. A known-hosts entry stored under an older `spook-` alias does not automatically establish trust for the IP address.

`spook ip` exits with status 3 for VMs configured with `--network none`. `spook network list` distinguishes a disabled adapter from a lost attachment. An attached adapter alone cannot tell you whether the guest finished booting or a service is answering.

## Automate a job

Use `--no-input` and pipe one guest password to `spook run worker --password-stdin` on first boot. Keep the password out of shell arguments and logs. The signed writer needs host authorization during creation, separately from the guest password.

Have your job report success to CI. For an optional login check after verifying the host key and configuring your own credentials, use `ssh -o BatchMode=yes -o StrictHostKeyChecking=yes -o ConnectTimeout=10 "builder@$(spook ip worker)" true`. Set a deadline in your job. A working login alone says nothing about the script result.

## Connect a host to Server

`spook connect` enrolls no guest accounts and opens no shell inside the VM. It connects an enrolled **host** to [Server](Server.md). Desktop shows the reserved address if shared. Continue to verify the guest’s identity and reachability with your own tools.

## Migrate existing workflows

Follow the [command migration table](Migration.md) and upgrade the CLI and daemon together. The daemon checks the XPC protocol for each request. Explicit network requests require version 4.

- Replace interactive shells, remote execution and file transfers with your SSH and SCP clients. Use `spook ip NAME` to look up the reserved address.
- For new guests, supply `--offline-keys` with `--ssh-key` at creation. For existing machines, manage accounts and authorized keys from inside the guest. Review any unbooted VM created with older online key settings before starting it. Spooktacular no longer installs queued keys at runtime.
- Use a template captured before first boot. A prepared clone can share host keys and credentials with its parent. Isolate it and rotate those credentials using your own guest administration tools before allowing connections.
- Replace readiness flags and guest probes with checks managed by your deployment system. Use [Stop and restart a guest safely](Lifecycle.md) for native shutdown.
