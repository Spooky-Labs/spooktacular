# 🩺 Getting help with Spooktacular

![](.github/art/support.svg)

Start with the last step that worked. Did the host install the service, did the service start the VM, and did the guest finish setup? Those are three separate checks. If you’re adapting automation from v0.5.7, [compare the commands](Documentation/Guides/Migration.md) before diagnosing a missing flag.

## First checks

Run these on the **host Mac** using the account that manages the VMs.

```sh
spook --version
spook service status
spook doctor
spook info
spook ps -a
```

## 🖥️ Server and Desktop

First confirm the VM state locally using the commands above. Then check `spook connect status --json` as the registered operator.

| Symptom | Next check |
| --- | --- |
| Host absent or out of date | Check the outbound [Mac connection](Documentation/Guides/Server.md#verify-the-connection), host certificate pin and report age. An open terminal running `spook connect` must stay open until you install automatic startup. |
| App cannot connect | Verify the [Desktop listener](Documentation/Guides/Desktop.md#recover-a-connection), trusted hostname and HTTP/2. The Mac connector port uses different credentials. |
| No launch action | Demo mode and viewer tokens cannot submit launches. Confirm the device has operator access to the intended server. |
| A free slot cannot take a VM | Check the [placement rules](Documentation/Guides/LaunchTemplates.md#review-placement), the profile on each Mac and the source instance ID after a new pull. |
| Launch response lost | Check the request ID in inventory before retrying. A new request could start additional guests. |

For a Server or Desktop problem, [file an issue](https://github.com/Spooky-Labs/spooktacular/issues/new/choose) with the product, versions and steps to reproduce. Remove tokens, private keys, host identifiers, registry names, user data and logs containing sensitive details from reports.

## 📦 Install and service

| What you see | What to check |
| --- | --- |
| Homebrew reports failure but `spook` runs | Check the [Homebrew retry guide](Documentation/Reference/Homebrew.md#retry-an-interrupted-installation) before removing anything. |
| `spook` is missing | Check that the installer finished and that `/usr/local/bin` is on your PATH. |
| Installer reports a generic failure | Check `spook ps -a` and, with 0.8.2 or later installed, `spook doctor --upgrade`. [Find the cause in the installer log](Documentation/Guides/Installation.md#upgrade-an-existing-installation) and share only a redacted error. |
| The installer refuses to replace files | The package can upgrade a package installation. It refuses to take over a legacy ZIP installation. Keep the existing service and VM storage intact. Include the error in a support request. |
| A guest installation stalls | Check free space on the VM and image volumes. Request cancellation with `spook install cancel NAME`. Wait for cleanup before retrying. |
| Client and service report incompatible protocols | Install both from the same build. Check `command -v spook` for a stale binary earlier in your PATH. |

## 🖥️ Startup and guest setup

Use `spook inspect dev` and `spook logs dev --since 10m` with the affected guest’s name. Verify the actual state before retrying a start or restart.

| What you see | What to check |
| --- | --- |
| A VM starts but the setup result is missing | Check the guest’s `/private/var/db/com.spooktacular.user-data/exit-code` as root. A script can still be running or have been interrupted. [Check first-boot setup](Documentation/Guides/AWS.md). |
| The runner never comes online | Confirm the [runner script](examples/README.md) completed in the guest. Registration with your CI provider is a separate step. |
| An offline public key fails at login | Confirm the guest account, matching private key and trusted host fingerprint. [Check the managed key file](Documentation/Guides/GuestAccess.md). |
| A job fails after logout | Check `spook ps -a` and the guest job result. A forwarded agent may be tied to the original host session. |
| SSH works but a script cannot reach HTTPS | Review the failing endpoint and the [EC2 network checks](Documentation/Testing/EC2Retest.md#ec2-networking). |
| A third macOS VM won’t start | Paused VMs also occupy a slot. Shut down an unused guest before starting another one. |
| A prepared clone shares its parent’s host keys | Prefer an unbooted template. Isolate any prepared clone until you rotate inherited credentials and server keys. |
| A script needs to run before login | Stage it with `create --user-data` on a fresh macOS guest. Use `--no-remote-login` for script-only machines. |
| SSH connects but authentication fails | Check the guest username and credentials. Linux imports retain the accounts on the original disk. A reachable port only confirms that the guest accepted a TCP connection. |
| A shutdown request times out | Check for a macOS confirmation prompt. Shut down inside the guest if needed, then confirm `stopped` with `spook ps -a`. A forced stop can lose data. |

## Where to ask

- [Manage guest access](Documentation/Guides/GuestAccess.md) with your own client and verify job completion independently.
- [Share a script](https://github.com/Spooky-Labs/spooktacular/discussions) with the guest OS, tested version and cleanup instructions. Remove secrets first.
- [Ask a question](https://github.com/Spooky-Labs/spooktacular/discussions/categories/q-a) for help with installation, networking and VM workflows.
- [Report a reproducible bug](https://github.com/Spooky-Labs/spooktacular/issues/new?template=bug.yml) or [suggest a feature](https://github.com/Spooky-Labs/spooktacular/issues/new?template=feature.yml).
- [Report a documentation problem](https://github.com/Spooky-Labs/spooktacular/issues/new?template=documentation.yml) or [an accessibility barrier](https://github.com/Spooky-Labs/spooktacular/issues/new?template=accessibility.yml).
- [Report a vulnerability privately](SECURITY.md). Keep sensitive details out of public threads.

For public reports, include the CLI version, install method, source commit if applicable, Mac chip, host and guest OS versions, a minimal command and the error. Replace real names, paths and addresses with examples. Keep credentials, host keys, machine identifiers, raw diagnostic output and VM images private.
