## Spooktacular 0.5.1 for Apple Silicon

Check a dedicated APFS volume before installing a guest. Run `spook doctor --storage /Volumes/Dev` as the registered operator after preparing the private `Spooktacular` directory.

- The service checks read access without creating files. A successful check still requires a real installation to verify writes.
- A move preview now fails for a missing or inaccessible directory. A create preview labels storage access as unverified.
- Dedicated storage checks run off the VM management thread. A timed-out read cannot register a guest later.
- SSH timeouts identify the reserved IPv4 address and guest MAC so you can check the DHCP lease. This release does not change how vmnet assigns addresses.

Upgrade the CLI and daemon together. Keep SIP enabled. macOS may require user approval for a volume. See the [two-volume guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.1/docs/ec2-storage.md).

### Verify a CI-built download

Use a current [GitHub CLI](https://cli.github.com/manual/gh_attestation_verify). Download the artifact and `Spooktacular-0.5.1.sigstore.json` from the same release into an empty directory. Run this there. No GitHub login or token is required. The public tag lookup and initial trust data download need network access.

```sh
version=0.5.1
commit=$(curl -fsSL -H 'Accept: application/vnd.github.sha' \
  "https://api.github.com/repos/Spooky-Labs/spooktacular/commits/v$version") &&
gh attestation verify "Spooktacular-$version-macos-arm64.pkg" \
  --bundle "Spooktacular-$version.sigstore.json" \
  --repo Spooky-Labs/spooktacular \
  --signer-workflow Spooky-Labs/spooktacular/.github/workflows/release.yml \
  --source-ref "refs/tags/v$version" --source-digest "${commit:?Missing tag commit}"
```

The same bundle covers the ZIP and the three recipe JSON files. Substitute the filename to check each download. If you already have an independently trusted full commit SHA, set `commit` to that SHA instead of looking up the tag. Stop if either command fails.

[EC2 Mac retest checklist](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.1/docs/ec2-retest.md)

### Install on a clean Mac

Follow the [Homebrew and package guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.1/docs/homebrew.md) for the Spooky Labs tap. For a direct install, download the `.pkg` and its `.pkg.sha256` file into an empty directory. Run the following there and finish the installation in Installer.

```sh
shasum -a 256 -c Spooktacular-*.pkg.sha256 && open Spooktacular-*.pkg
```

On the first direct package install, run the setup command as the existing Mac user who will manage the VMs. Homebrew sets up the service automatically.

```sh
sudo /bin/bash /Applications/Spooktacular.app/Contents/Resources/service-control configure "$USER"
spook service status
man spook
```

**Existing ZIP installations** have no automatic migration path. Keep your current installation in place and back up stopped guests before changing installation methods. The package refuses to overwrite a manual installation.

[Quick start](https://github.com/Spooky-Labs/spooktacular#quick-start) · [Manual](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.1/docs/spook.1) · [Changes since v0.5.0](https://github.com/Spooky-Labs/spooktacular/compare/v0.5.0...v0.5.1)
