## Spooktacular 0.8.2 for Apple Silicon

Find out what would block an upgrade and where a dedicated disk check fails, without stopping guests or writing to their disks.

### What’s new

- Run `spook doctor --upgrade` on an installed 0.8.2 host before your next update. It names active and paused guests, pending work and installer maintenance. Ordinary `spook doctor` still allows running guests.
- `spook doctor --storage /Volumes/SpookA` checks the APFS mount, compares the UUID with any registration at that path, verifies the private folder and asks `spookd` to list it. It stops at the first failure.
- Use `--json` to collect results. Failed checks exit 3. The [installer guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.8.2/Documentation/Guides/Installation.md#upgrade-an-existing-installation) shows where to look when Installer returns a generic error.

### Setup and prerequisites

Use an Apple Silicon Mac with macOS 27 or later and administrator access. On older builds, check `spook ps -a`, resume paused guests, shut down all guests and let pending work finish before upgrading. Back up stopped guests. Homebrew users can run `brew update` and `brew upgrade --cask spooktacular`. Confirm `spook --version` and `spook service status` both report 0.8.2.

### Testing focus areas

| Scenario | Try this | Expected result |
| --- | --- | --- |
| Clean host | [Install on a fresh Mac](https://github.com/Spooky-Labs/spooktacular/blob/v0.8.2/Documentation/Testing/EC2Retest.md#clean-provisioning) and run `spook doctor --upgrade` as the operator. | An idle, healthy host passes without a desktop login. |
| Existing installation | Record the accounts and inventory, upgrade an idle host and [check a paused guest](https://github.com/Spooky-Labs/spooktacular/blob/v0.8.2/Documentation/Testing/EC2Retest.md#check-upgrade-readiness). | Accounts and inventory survive. The upgrade check exits 3 until the guest is resumed and shut down. |
| Dedicated disk | [Check a disposable mount](https://github.com/Spooky-Labs/spooktacular/blob/v0.8.2/Documentation/Testing/EC2Storage.md#check-service-access) with a missing folder, then a prepared one. | The first check creates nothing. The second reports whether the service can read the folder. |
| Unattended reboot | [Recheck the mount](https://github.com/Spooky-Labs/spooktacular/blob/v0.8.2/Documentation/Testing/EC2Retest.md#check-unattended-recovery) before intervening, then verify a disposable guest’s data. | The same registered volume and data return. Record any manual step or automatic login separately. |

### Known issues

Upgrade readiness is a snapshot. Installer checks again under its own lock. A successful directory listing leaves write access and guest startup untested. Storage probes can trigger a host privacy prompt or time out. The package leaves mount and privacy policies unchanged.

### How to report feedback

[Search existing issues](https://github.com/Spooky-Labs/spooktacular/issues) or [report a bug](https://github.com/Spooky-Labs/spooktacular/issues/new?template=bug.yml). Include the release, host and guest OS versions, session type, sanitized command, exit status, expected and actual results, and final VM state. Keep credentials, addresses, identifiers, raw logs and benchmark data private. [Report security issues privately](https://github.com/Spooky-Labs/spooktacular/security/advisories/new).

### Verify a CI-built download

Use a current [GitHub CLI](https://cli.github.com/manual/gh_attestation_verify). Download the artifact and `Spooktacular-0.8.2.sigstore.json` from the same release into an empty directory. Run this there. No GitHub login or token is required. The public tag lookup and initial trust data download need network access.

```sh
version=0.8.2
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

Follow the [Homebrew and package guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.8.2/Documentation/Reference/Homebrew.md) for the Spooky Labs tap. For a direct install, download the `.pkg` and its `.pkg.sha256` file into an empty directory. Run the following there and finish the installation in Installer.

```sh
shasum -a 256 -c Spooktacular-*.pkg.sha256 && open Spooktacular-*.pkg
```

On the first direct package install, run the setup command as the existing Mac user who will manage the VMs. Homebrew sets up the service automatically.

```sh
sudo /bin/bash /Applications/Spooktacular.app/Contents/Resources/service-control configure "$USER"
spook service status
man spook
```

[Quick start](https://github.com/Spooky-Labs/spooktacular/tree/v0.8.2#quick-start) · [Manual](https://github.com/Spooky-Labs/spooktacular/blob/v0.8.2/Installer/Resources/spook.1) · [Changes since v0.8.1](https://github.com/Spooky-Labs/spooktacular/compare/v0.8.1...v0.8.2)
