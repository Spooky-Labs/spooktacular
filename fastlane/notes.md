## Spooktacular 0.8.1 for Apple Silicon

This package checks for a newer installation before it stops the service. Repeating setup with different accounts now tells you which accounts are already configured.

### What’s new

- The installer checks the package receipt and the app on disk independently. It refuses an older release or a lower app build before detaching the service or replacing the CLI. Reinstalling the same build remains supported.
- `configure` accepts the saved accounts and rejects conflicting arguments. If you omit the service account on an existing host, it keeps the saved service user.
- The [repair guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.8.1/Documentation/Guides/Installation.md#repair-a-version-mismatch) explains how to identify mixed versions and restore a matching installation.

### Setup and prerequisites

Use an Apple Silicon Mac running macOS 27 or later with administrator access. Record `spook ps -a`, shut down all guests, wait for pending work and back up stopped VMs. Homebrew users can run `brew update` followed by `brew upgrade --cask spooktacular`. Verify `spook --version` and `spook service status` both report 0.8.1.

### Testing focus areas

| Scenario | Try this | Expected result |
| --- | --- | --- |
| Upgrade | Start with a [verified clean baseline](https://github.com/Spooky-Labs/spooktacular/blob/v0.8.1/Documentation/Testing/EC2Retest.md#install-and-check) of 0.7.0 or 0.8.0 with a dedicated service user. Upgrade the idle host. | The operator, service user and VM inventory stay the same. |
| Repeat setup | Repeat the original configuration, then [supply a conflicting service account](https://github.com/Spooky-Labs/spooktacular/blob/v0.8.1/Documentation/Testing/EC2Retest.md#compare-the-service-accounts). | The first call succeeds. The second exits nonzero and leaves the job and storage unchanged. |
| Repair | Reinstall the same signed package on an idle host. | Both versions match and the original operator can list the same guests. |
| Older installer | Only if a newer build is available, try installing 0.8.1 over it on a disposable host. | The installer refuses before service unload. The newer app, CLI and receipt stay in place. |

### Known issues

The check belongs to the incoming installer. **Packages released before 0.8.1 can still leave mixed versions.** Never install one over a newer release to create a test baseline. Changing accounts requires a separate migration. The installer still refuses to adopt a manual ZIP installation.

### How to report feedback

[Search existing issues](https://github.com/Spooky-Labs/spooktacular/issues) or [report a bug](https://github.com/Spooky-Labs/spooktacular/issues/new?template=bug.yml). Include the release, host and guest OS versions, session type, sanitized command, exit status, expected and actual results, and final VM state. Keep credentials, addresses, identifiers, raw logs and benchmark data private. [Report security issues privately](https://github.com/Spooky-Labs/spooktacular/security/advisories/new).

### Verify a CI-built download

Use a current [GitHub CLI](https://cli.github.com/manual/gh_attestation_verify). Download the artifact and `Spooktacular-0.8.1.sigstore.json` from the same release into an empty directory. Run this there. No GitHub login or token is required. The public tag lookup and initial trust data download need network access.

```sh
version=0.8.1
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

Follow the [Homebrew and package guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.8.1/Documentation/Reference/Homebrew.md) for the Spooky Labs tap. For a direct install, download the `.pkg` and its `.pkg.sha256` file into an empty directory. Run the following there and finish the installation in Installer.

```sh
shasum -a 256 -c Spooktacular-*.pkg.sha256 && open Spooktacular-*.pkg
```

On the first direct package install, run the setup command as the existing Mac user who will manage the VMs. Homebrew sets up the service automatically.

```sh
sudo /bin/bash /Applications/Spooktacular.app/Contents/Resources/service-control configure "$USER"
spook service status
man spook
```

[Quick start](https://github.com/Spooky-Labs/spooktacular/tree/v0.8.1#quick-start) · [Manual](https://github.com/Spooky-Labs/spooktacular/blob/v0.8.1/Installer/Resources/spook.1) · [Changes since v0.8.0](https://github.com/Spooky-Labs/spooktacular/compare/v0.8.0...v0.8.1)
