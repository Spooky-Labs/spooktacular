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

## Check VM state and connect independently

![Check VM state and the reserved address on the host, then use your own SSH client if needed.](../Assets/access.svg)

Run these commands on the host for the `worker` example. The reserved address exists even if the guest is stopped. Wait for macOS to finish enabling Remote Login before connecting.

```sh
spook ps -a
spook ip worker
ssh -i ~/.ssh/id_ed25519 "builder@$(spook ip worker)"
```

Use your own SSH configuration, private keys and host trust records. Verify the guest fingerprint through an independent trusted channel before accepting it. A recycled IP address can belong to a new VM. Investigate any change in the host key before reconnecting. A known-hosts entry stored under an older `spook-` alias does not automatically establish trust for the IP address.

## Automate a job

Use `--no-input` and pipe one guest password to `spook run worker --password-stdin` on first boot. Keep the password out of shell arguments and logs. The signed writer needs host authorization during creation, separately from the guest password.

Have your job report success to CI. For an optional login check after verifying the host key and configuring your own credentials, use `ssh -o BatchMode=yes -o StrictHostKeyChecking=yes -o ConnectTimeout=10 "builder@$(spook ip worker)" true`. Set a deadline in your job. A working login alone says nothing about the script result.

## Connect a host to Server

`spook connect` enrolls no guest accounts and opens no shell inside the VM. It connects an enrolled **host** to the [Server preview](Server.md). Desktop shows the reserved address if shared. Continue to verify the guest’s identity and reachability with your own tools.

## Migrate existing workflows

Follow the [command migration table](Migration.md) and upgrade the CLI and daemon together. This change uses version 2 of the local XPC protocol. Older clients and services cannot be mixed with the new package.

- Replace interactive shells, remote execution and file transfers with your SSH and SCP clients. Use `spook ip NAME` to look up the reserved address.
- For new guests, supply `--offline-keys` with `--ssh-key` at creation. For existing machines, manage accounts and authorized keys from inside the guest. Review any unbooted VM created with older online key settings before starting it. Spooktacular no longer installs queued keys at runtime.
- Use a template captured before first boot. A prepared clone can share host keys and credentials with its parent. Isolate it and rotate those credentials using your own guest administration tools before allowing connections.
- Replace readiness flags and guest probes with checks managed by your deployment system. Use [Stop and restart a guest safely](Lifecycle.md) for native shutdown.
