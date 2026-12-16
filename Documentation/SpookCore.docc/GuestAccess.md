# Connect from CI or an EC2 Mac

Separate the guest's network address, SSH server identity, and user credentials when diagnosing a failed login.

## Overview

### Check three different signals

@Image(source: "Access.png", alt: "First check runtime state with spook ps, then the SSH greeting with spook wait, then authenticated access with spook exec.")

- Term Running: The daemon has an active VM. It can still be booting the guest OS.
- Term Ready for SSH: The guest has sent a valid SSH identification line. This probe never saves a host key or tries a password.
- Term Authenticated: OpenSSH verified the server and the guest accepted credentials for the selected user. A command such as `spook exec ci -- sw_vers` can now return a result.

### Prepare a new build guest

Start with a trusted host-to-guest network. Make the matching private key available to OpenSSH on the host, either at its normal location or through the host's SSH agent. The example assumes a Keychain entry named `spook-ci` that the current session can read without interaction. Substitute your CI secret provider as needed.

```shell
spook create ci --ssh-key ~/.ssh/id_ed25519.pub
security find-generic-password -s spook-ci -w | spook run ci --password-stdin --wait
spook exec ci -- sw_vers
```

On macOS 27, the Virtualization framework creates the initial account and enables Remote Login. The CLI then uses OpenSSH to install the public key. OpenSSH invokes `spook` through `SSH_ASKPASS` for that single login. A private pipe carries the password. The remote key installation command receives no password on standard input. Provisioning accepts the first server key for the VM alias and refuses a changed key. First contact depends on trust in the network. For stronger assurance verify the server fingerprint through a trusted independent channel before provisioning.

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

### Recover an existing password-only guest

With version 0.3.0 or later, supply the current password and the desired public key. This leaves the saved creation settings intact.

```shell
security find-generic-password -s spook-ci -w | spook provision ci --ssh-key ~/.ssh/id_ed25519.pub --password-stdin
spook exec ci -- sw_vers
```

If the key was saved during creation, omit `--ssh-key` to retry that saved set. On an older release, connect interactively with `spook ssh ci`, verify the fingerprint, and authorize your public key in the guest.

### Interpret an OpenSSH error

**Host key verification failed.** Check the operator's known-hosts database for the VM's ``Machine/hostAlias``. The SSH client uses this alias even when connecting to a numeric IP address. A trusted IP entry alone is insufficient. Exit status 255 can have other causes, so read the accompanying error.

**Permission denied.** Check the guest user and the matching private key on the Mac host. The first-boot password is never saved for later logins.

**Connection timed out.** Check `spook ps`, `spook network list`, and `spook wait ci`. Confirm Remote Login is enabled and check for a conflicting route on the host.

> Warning: Investigate changed server keys before replacing trust records. Avoid disabling host key verification to get a job past its first connection.

See ``SSHGreeting`` for readiness, ``GuestShell`` for provisioning, and ``Remote`` for batch execution.
