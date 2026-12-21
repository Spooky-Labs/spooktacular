## Spooktacular 0.8.0 for Apple Silicon

Homebrew and direct downloads now use one signed, notarized macOS package. **If your automation downloads the binary ZIP, [switch to the package installer](https://github.com/Spooky-Labs/spooktacular/blob/v0.8.0/docs/migration.md#switch-to-the-package-installer) before upgrading.**

### What’s new

- The standalone ZIP and `install.sh` have been retired. Existing Homebrew and direct package users can keep their current upgrade process.
- New and upgraded system jobs identify Spooktacular in their LaunchDaemon configuration. The service keeps the saved operator and service user.
- The [EC2 Mac guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.8.0/Documentation/AWS.md#install-from-ec2-user-data) shows how to install from root user data and run the CLI as `ec2-user` before anyone signs in at the desktop.

### Setup and prerequisites

Use an Apple Silicon Mac running macOS 27 or later with administrator access. Record `spook ps -a`, shut down all guests, let pending work finish and back up stopped VMs. Use a separate clean host for each first-install test. Homebrew users can run `brew update` followed by `brew upgrade --cask spooktacular`.

### Testing focus areas

| Scenario | Try this | Expected result |
| --- | --- | --- |
| Clean installation | Install with Homebrew or follow the direct package steps below. Run `spook service status` and `spook doctor` as the operator. | The client and service report 0.8.0 and the service is online. |
| Upgrade from 0.7.0 | [Check the LaunchDaemon](https://github.com/Spooky-Labs/spooktacular/blob/v0.8.0/docs/ec2-retest.md#install-and-check) after upgrading a package with a separate service user. | Both accounts and the VM inventory are preserved. The job identifies `com.spooktacular.app`. |
| EC2 Mac | Install from root user data on a clean host. Reboot and check the service over SSH before a desktop login. | The intended operator can reach the service without desktop interaction. |
| Busy host | Attempt a direct package upgrade with a disposable VM running. | The installer refuses to unload the busy service. Stop the VM, let work finish and retry. |

### Known issues

The installer refuses to overwrite an existing standalone ZIP installation. Preserve your current service and library. Back up stopped guests and use a clean host to evaluate the new package.

The LaunchDaemon association does not grant access to external volumes. Check dedicated storage separately with `spook doctor --storage` and the volume’s mount path.

### How to report feedback

[Search existing issues](https://github.com/Spooky-Labs/spooktacular/issues) or [report a bug](https://github.com/Spooky-Labs/spooktacular/issues/new?template=bug.yml). Include the release, host and guest OS versions, session type, sanitized command, exit status, expected and actual results, and final VM state. Keep credentials, addresses, identifiers, raw logs and benchmark data private. [Report security issues privately](https://github.com/Spooky-Labs/spooktacular/security/advisories/new).

### Verify a CI-built download

Use a current [GitHub CLI](https://cli.github.com/manual/gh_attestation_verify). Download the artifact and `Spooktacular-0.8.0.sigstore.json` from the same release into an empty directory. Run this there. No GitHub login or token is required. The public tag lookup and initial trust data download need network access.

```sh
version=0.8.0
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

Follow the [Homebrew and package guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.8.0/docs/homebrew.md) for the Spooky Labs tap. For a direct install, download the `.pkg` and its `.pkg.sha256` file into an empty directory. Run the following there and finish the installation in Installer.

```sh
shasum -a 256 -c Spooktacular-*.pkg.sha256 && open Spooktacular-*.pkg
```

On the first direct package install, run the setup command as the existing Mac user who will manage the VMs. Homebrew sets up the service automatically.

```sh
sudo /bin/bash /Applications/Spooktacular.app/Contents/Resources/service-control configure "$USER"
spook service status
man spook
```

[Quick start](https://github.com/Spooky-Labs/spooktacular/tree/v0.8.0#quick-start) · [Manual](https://github.com/Spooky-Labs/spooktacular/blob/v0.8.0/docs/spook.1) · [Changes since v0.7.0](https://github.com/Spooky-Labs/spooktacular/compare/v0.7.0...v0.8.0)
