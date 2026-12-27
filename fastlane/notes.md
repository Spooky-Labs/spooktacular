## Spooktacular 0.9.0 for Apple Silicon

You can now connect a Mac to Spooktacular Server and see its VMs from one place. Start with inventory only, then choose which workloads the server can run. If you manage VMs locally, there’s nothing to enroll.

### What’s new

- Run `spook connect https://HOST:PORT` in the foreground or use `spook connect install` to reconnect at boot. The Mac opens the connection using mutual TLS.
- Check the connection with `spook connect status --json`. Removing automatic startup keeps the enrollment files and assignment history.
- Protect scripts against reused VM names. Add `--if-instance` to `run`, `stop` or `rm` to require a specific VM UUID before acting.

### Setup and prerequisites

Use an Apple Silicon Mac running macOS 27 or later. Back up stopped guests. On v0.8.2, run `spook doctor --upgrade` and resolve any blockers first. Homebrew users can run `brew update` and `brew upgrade --cask spooktacular`. Confirm the CLI and service both report 0.9.0.

The optional [server preview](https://github.com/Spooky-Labs/spooktacular/blob/v0.9.0/Documentation/Testing/ServerTesting.md) requires access to Spooktacular Server v0.1.0 and a host certificate. Use an isolated Mac for workload tests.

### Testing focus areas

| Scenario | Try this | Expected result |
| --- | --- | --- |
| Standalone upgrade | Record the inventory, upgrade an idle Mac and run `spook ps -a` again. | The same guests appear. No connection starts without enrollment. |
| Reused VM name | Run `spook run test --if-instance 11111111-1111-4111-8111-111111111111` on a stopped test guest with a different UUID. | The command fails and the guest stays stopped. |
| Inventory only | Connect without `profiles.json`, then check status and the server inventory. | The server sees the Mac and its guests. It cannot start workloads. |
| Lost connection | Revoke the host pin on a test server and restore it after the Mac disconnects. | The server rejects the revoked identity. Inventory resumes after trust is restored. |
| Startup at boot | Install the connection, reboot an idle test Mac, then drain and uninstall the connection. | The Mac reconnects as the operator. Uninstall removes automatic startup and preserves enrollment. |

### Known issues

The server preview supports trusted workloads on isolated infrastructure. Disposable jobs and GitHub runners require the operator and service to use the same account for read-only sharing. Disconnecting a Mac leaves running guests in place. Drain the host and finish work before removing startup or upgrading.

### How to report feedback

[Search existing issues](https://github.com/Spooky-Labs/spooktacular/issues) or [report a bug](https://github.com/Spooky-Labs/spooktacular/issues/new?template=bug.yml). Include the release, host and guest OS versions, session type, sanitized command, exit status, expected and actual results, and final VM state. Keep credentials, addresses, identifiers, raw logs and benchmark data private. [Report security issues privately](https://github.com/Spooky-Labs/spooktacular/security/advisories/new).

### Verify a CI-built download

Use a current [GitHub CLI](https://cli.github.com/manual/gh_attestation_verify). Download the artifact and `Spooktacular-0.9.0.sigstore.json` from the same release into an empty directory. Run this there. No GitHub login or token is required. The public tag lookup and initial trust data download need network access.

```sh
version=0.9.0
commit=$(curl -fsSL -H 'Accept: application/vnd.github.sha' \
  "https://api.github.com/repos/Spooky-Labs/spooktacular/commits/v$version") &&
gh attestation verify "Spooktacular-$version-macos-arm64.pkg" \
  --bundle "Spooktacular-$version.sigstore.json" \
  --repo Spooky-Labs/spooktacular \
  --signer-workflow Spooky-Labs/spooktacular/.github/workflows/release.yml \
  --source-ref "refs/tags/v$version" --source-digest "${commit:?Missing tag commit}"
```

If you already have an independently trusted full commit SHA, set `commit` to that SHA instead of looking up the tag. Stop if either command fails.

### Install on a clean Mac

Follow the [Homebrew and package guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.9.0/Documentation/Reference/Homebrew.md) for the Spooky Labs tap. For a direct install, download the `.pkg` and its `.pkg.sha256` file into an empty directory. Run the following there and finish the installation in Installer.

```sh
shasum -a 256 -c Spooktacular-*.pkg.sha256 && open Spooktacular-*.pkg
```

On the first direct package install, run the setup command as the existing Mac user who will manage the VMs. Homebrew sets up the service automatically.

```sh
sudo /bin/bash /Applications/Spooktacular.app/Contents/Resources/service-control configure "$USER"
spook service status
man spook
```

[Quick start](https://github.com/Spooky-Labs/spooktacular/tree/v0.9.0#quick-start) · [Manual](https://github.com/Spooky-Labs/spooktacular/blob/v0.9.0/Installer/Resources/spook.1) · [Changes since v0.8.2](https://github.com/Spooky-Labs/spooktacular/compare/v0.8.2...v0.9.0)
