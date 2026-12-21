# Connect from CI or an EC2 Mac

Install a public key on the stopped disk, verify the guest’s identity on first contact and check that the job can log in without a prompt.

## Overview

### Install a public key before boot

On a fresh macOS restore or an unbooted macOS template, use `--offline-keys` to install a public key while the disk is mounted. The host operator needs sudo and access to the guest Data volume. Omit the flag to keep the usual first-boot SSH installation.

```shell
spook create worker --user builder --ssh-key ~/.ssh/id_ed25519.pub --offline-keys
spook run worker
```

Set the guest administrator password when prompted. macOS creates the account and enables Remote Login. The key is already on disk. A plain `run` returns after startup without sending the password over SSH, probing port 22 or waiting for a login. You can add `--user-data ./setup.sh` during creation to run a separate script as guest root.

Once Remote Login is available, run `spook ssh worker` with the matching private key available to OpenSSH. Verify the host fingerprint through a trusted channel before accepting it. The offline writer cannot establish host trust. After that first connection, use `spook wait worker --authenticated` for batch checks. A connection made directly to the IP uses a different known-hosts entry.

Repeat `--ssh-key` for additional public keys, up to 64. The guest’s `/etc/ssh/sshd_config.d/50-spooktacular.conf` tells OpenSSH to look in both `~/.ssh/authorized_keys` and `/etc/ssh/spooktacular/authorized_keys/%u`, where `%u` expands to the login name. The guest reads the root-owned file directly. No key-copy job runs at boot.

To revoke access, remove the matching line from `/etc/ssh/spooktacular/authorized_keys/builder` as a guest administrator, substituting the actual login name. Check the home file for a separate grant. Test a new connection before closing your recovery session. Restoring an older snapshot can restore a key. Capture templates **before** adding offline keys. Spooktacular refuses to turn a VM created with this option into a template.

### Run a script with Remote Login off

If you only need a one-time setup task, put the commands in a trusted, nonempty UTF-8 Bash file of at most 1 MiB. Leave secrets out of it. Run these commands on the host.

```shell
spook create build --user-data ./setup.sh --no-remote-login
spook run build
```

Authorize the host writer during creation. Set the guest password on first boot. The guest runs the script once as root after the account and home directory exist. Handle network retries in the script. Arrange for it to report success or failure to your system. See <doc:AWS> for the exit-code file and recovery after interruption.

The checks below are for guests with Remote Login enabled.

### Check three different signals

@Image(source: "Access.png", alt: "First check runtime state with spook ps, then the SSH greeting with spook wait, then authenticated access with spook exec.")

- Term Running: The daemon has an active VM. It can still be booting the guest OS.
- Term Ready for SSH: The guest has sent a valid SSH identification line. This probe never saves a host key or tries a password.
- Term Authenticated: OpenSSH verified the server and the guest accepted credentials for the selected user. A command such as `spook exec ci -- sw_vers` can now return a result.

### Verify an unattended job

Run these commands from the account and launch context that will run your job. Use a running guest with a verified host key and a working SSH key.

```shell
spook doctor --guest ci --json
spook wait ci --https github.com --timeout 120
```

`doctor --guest` reports two checks for the same running VM. The service reads the SSH greeting on port 22. The operator’s OpenSSH client runs `true` with strict host key checking, even if the service missed the greeting. Any failed check makes doctor exit 3. A successful greeting alone cannot confirm that the job has access to a key.

`wait --https` uses verified batch SSH directly to send an HTTPS HEAD request from the guest. Supply a DNS name without a scheme, path or port. HTTP 2xx or 3xx at the root passes. The probe does not follow redirects or test the full download path. The deadline covers SSH and HTTPS retries. An expired HTTPS wait returns 124. Plain `wait` requires only the greeting.

After a failed `run --wait`, inspect `spook ps -a` before trying another start. For a running guest with a trusted host key, use `spook exec ci --no-input --timeout 15 -- true` to check login independently.

Only an explicit denial for `spookd` triggers a greeting check from `spook` in the operator’s session. It uses the remaining wait time and the same guest address. If the SSH server responds and the same boot is still running, doctor reports a successful greeting with an advisory. If both processes are denied, the greeting fails. An interactive session and an unattended job can have different access.

If the host reports a Local Network denial, check System Settings > Privacy & Security > Local Network for the responsible app if listed. The purpose string in the app explains the request. It grants no permission by itself. A refusal, an unreachable route or a missing SSH greeting has other possible causes. Compare the reserved address with the actual lease and check Remote Login. For a login failure, check the fingerprint, guest account and keys available to the job. Leave host key verification enabled.

### Wait for a provisioned guest in CI

Choose the command that matches the current state of the VM.

- **Already running** — `spook wait ci --authenticated --timeout 120`
- **Stopped** — `spook run ci --wait-authenticated --timeout 120`
- **Due for a reboot** — `spook restart ci --wait-authenticated --timeout 120`

The job needs a trusted host key for the VM alias and a working noninteractive SSH credential. The CLI uses the operator’s OpenSSH client to run `true` over a fresh connection. It skips the separate greeting check and confirms the same VM boot is still running after login. It retries recognized startup connection errors within the deadline. An untrusted key or failed authentication stops the check. Verify the fingerprint before updating trust.

Keep the normal provisioning steps for first boot and clone key rotation. For outbound HTTPS, run `spook wait ci --https github.com` separately. A failed wait can leave a running guest. Check `spook ps -a` before retrying.

### Install a key over SSH instead

Start with a trusted host-to-guest network. Make the matching private key available to OpenSSH on the host, either at its normal location or through the host's SSH agent. The example assumes a Keychain entry named `spook-ci` that the current session can read without interaction. Substitute your CI secret provider as needed.

```shell
spook create ci --ssh-key ~/.ssh/id_ed25519.pub
security find-generic-password -s spook-ci -w | spook run ci --password-stdin --wait --no-input
spook exec ci --no-input -- sw_vers
```

If you already created the VM without a key, supply `--ssh-key` on the first run. The CLI saves keys for provisioning retries only when you use `create --ssh-key` without `--offline-keys`.

On macOS 27, the Virtualization framework creates the initial account and enables Remote Login. In this example the CLI then uses OpenSSH to install the public key. OpenSSH invokes `spook` through `SSH_ASKPASS` for that single login. A private pipe carries the password. The remote key installation command receives no password on standard input. Provisioning accepts the first server key for the VM alias and refuses a changed key. First contact depends on trust in the network. For stronger assurance verify the server fingerprint through a trusted independent channel before provisioning.

### Add a local user

`spook account add` creates a standard account inside the guest. It leaves the guest's Remote Login access list unchanged. If macOS allows only selected users to connect over SSH, the new user can sign in locally but needs separate permission to connect remotely.

### Give each build guest its own identity

Capture a macOS template **before the first boot**. Apple applies guest provisioning once, on the first boot after restore. Each child can then set up its own account and generate its own SSH host keys.

```shell
spook create base
spook template create clean --from base
spook create job --from clean --ssh-key ~/.ssh/id_ed25519.pub
security find-generic-password -s spook-ci -w | spook run job --password-stdin --wait
spook exec job -- sw_vers
```

An already provisioned template copies accounts, credentials and SSH server keys from its disk. A new virtual Mac identifier and network address leave those keys unchanged. Each clone still has its own SSH alias. Verify its fingerprint independently before trusting it. Use a fresh template when guests need independent identities.

### Rotate host keys on a prepared clone

For a Mac template captured after first boot, create a new clone with the current daemon. The clone inherits the source account and login keys. Omit `--ssh-key` when rotating SSH server keys. The CLI rejects combining these operations. The operator must already trust the source under its Spooktacular alias in ~/.ssh/known_hosts. Use an existing login key available to the system SSH client or its agent. Before connecting under the new alias, run the following commands with a secret provider for the inherited guest administrator password.

    spook create rotated --from prepared
    spook run rotated --wait
    security find-generic-password -s spook-ci -w | spook provision rotated --rotate-host-keys --password-stdin --no-input
    spook exec rotated --no-input -- sw_vers

The rotation command verifies the source alias with strict host checking, checks the clone’s network adapter address, generates new stock host keys inside the guest and appends its new Ed25519 public key under the clone’s alias. It refuses to overwrite a known alias. It requires a template with a source instance UUID and a clone created with v0.4.1 or later. If a rotation is interrupted, verify the identity independently or recreate the disposable clone.

> Warning: The source and sibling clones can impersonate each other until rotation. Use this only on a trusted network with trusted images and siblings. Prefer a template captured before first boot. Rotation leaves accounts, authorized keys and other copied credentials intact.

### Provision a Mac from an unattended job

If macOS explicitly denies both greeting checks during key installation or clone key rotation, the operator’s CLI asks OpenSSH for an Ed25519 response at the same guest address. This includes first boot with saved keys and macOS environment creation. The check shares the original timeout and stops if the guest changes boots. A guest without an Ed25519 host key cannot complete this fallback.

The CLI discards the response. It never uses that key to identify the guest. First contact still requires a trusted network. Rotation still requires the template’s trusted host key and a working login key. The CLI never retries a password or rotation through this check.

Start a prepared clone with `spook run ci`, then let `spook provision ci --rotate-host-keys` handle readiness. A separate plain `wait` can stop a script before provisioning runs. After provisioning, use `spook wait ci --authenticated` to verify login. Plain `wait` and `doctor --guest` continue to report greeting denials.

### Recover a password-only guest or a timed-out first boot

If first boot times out, check `spook ps -a` before retrying. For a running VM, let `provision` wait for SSH and supply the current guest password and the desired public key. This leaves the saved creation settings intact. `run --password-stdin` only applies to the first macOS boot.

```shell
security find-generic-password -s spook-ci -w | spook provision ci --ssh-key ~/.ssh/id_ed25519.pub --password-stdin --timeout 1200 --no-input
spook exec ci --no-input -- sw_vers
```

If the key was saved during creation, omit `--ssh-key` to retry that saved set. On an older release, connect interactively with `spook ssh ci`, verify the fingerprint, and authorize your public key in the guest.

### Interpret an OpenSSH error

**Host key verification failed.** Check the operator's known-hosts database for the VM's ``Machine/hostAlias``. The SSH client uses this alias even when connecting to a numeric IP address. A trusted IP entry alone is insufficient. Exit status 255 can have other causes, so read the accompanying error.

**Permission denied.** Check the guest user and the matching private key on the Mac host. The first-boot password is never saved for later logins.

**Connection timed out.** Check `spook ps`, `spook network list`, and `spook wait ci`. Confirm Remote Login is enabled and check for a conflicting route on the host.

> Warning: Investigate changed server keys before replacing trust records. Avoid disabling host key verification to get a job past its first connection.

See ``SSHGreeting`` for readiness, ``GuestShell`` for provisioning, and ``Remote`` for batch execution.
