# Getting help with Spooktacular

Follow the [installation guide](README.md#install) on an Apple Silicon Mac.

## First checks

Run these on the **host Mac** using the account that manages the VMs.

```sh
spook --version
spook info
spook doctor
spook service status
spook ps -a
```

| What you see | What to check |
| --- | --- |
| Homebrew reports failure but `spook` runs | Check the [Homebrew retry guide](docs/homebrew.md#retry-an-interrupted-installation) before removing anything. |
| A VM starts but the setup result is missing | Check the guest’s `/private/var/db/com.spooktacular.user-data/exit-code` as root. A script can still be running or have been interrupted. [Check first-boot setup](Documentation/SpookCore.docc/AWS.md). |
| An offline public key fails at login | Confirm the guest account, matching private key and trusted host fingerprint. [Check the managed key file](Documentation/SpookCore.docc/GuestAccess.md). |
| macOS denies the SSH greeting check | Check `spook ps -a` before retrying a start. For a running guest with verified trust and credentials, try `spook wait NAME --authenticated`. |
| A job fails after logout | Run `spook doctor --guest NAME --json` in the job. Compare the SSH greeting and batch login checks. Verify the job still has a trusted host key and access to its own credentials. |
| A guest installation stalls | Check free space on the VM and image volumes. Request cancellation with `spook install cancel NAME`. Wait for cleanup before retrying. |
| SSH works but a recipe cannot reach HTTPS | Review the failing endpoint and the [EC2 network checks](docs/ec2-retest.md#ec2-networking). |
| `spook` is missing | Check that the installer finished and that `/usr/local/bin` is on your PATH. |
| The installer refuses to replace files | The ZIP installer requires a clean host. The package can upgrade a package installation but cannot take over a ZIP install. Keep the existing service and VM storage intact. Include the error in a support request. |
| A third macOS VM won’t start | Paused VMs also occupy a slot. Shut down an unused guest before starting another one. |
| `--wait` times out | Run `spook ps` before retrying. The guest can still be running. Check its state with `spook inspect NAME` and the reserved subnet with `spook network list`. |
| A new prepared clone has no trusted SSH key | Before first login, follow the [host key rotation steps](Documentation/SpookCore.docc/GuestAccess.md). Never disable host verification. |
| Scripts fail with a password-only guest | On a trusted network, use `spook provision NAME --ssh-key FILE --password-stdin` with the guest password from a secret provider. |
| SSH connects but authentication fails | Check the guest username and credentials. Linux imports retain the accounts on the original disk. A reachable port only confirms that the guest accepted a TCP connection. |
| A shutdown request times out | On a running macOS guest with SSH access, use `spook stop NAME --ssh`. For unattended use with trusted key login, add `--password-stdin` and pipe the guest administrator password. Forced power-off can lose data. |

## Where to ask

- [Check SSH readiness in CI](https://github.com/Spooky-Labs/spooktacular/discussions/66) to distinguish a reachable SSH port from a working login.
- [Share a recipe](https://github.com/Spooky-Labs/spooktacular/discussions/65) with the guest OS, tested version and cleanup instructions. Remove secrets first.
- [Ask a question](https://github.com/Spooky-Labs/spooktacular/discussions/categories/q-a) for help with installation, networking and VM workflows.
- [Report a reproducible bug](https://github.com/Spooky-Labs/spooktacular/issues/new?template=bug.yml) or [suggest a feature](https://github.com/Spooky-Labs/spooktacular/issues/new?template=feature.yml).
- [Report a documentation problem](https://github.com/Spooky-Labs/spooktacular/issues/new?template=documentation.md) or [an accessibility barrier](https://github.com/Spooky-Labs/spooktacular/issues/new?template=accessibility.yml).
- [Report a vulnerability privately](SECURITY.md). Keep sensitive details out of public threads.

For public reports, include the CLI version, Mac chip, host and guest OS versions, a minimal command and the error. Replace real names, paths and addresses with examples. Keep credentials, host keys, machine identifiers, raw diagnostic output and VM images private.
