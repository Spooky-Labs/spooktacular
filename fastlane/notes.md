## Spooktacular 0.5.0 for Apple Silicon

Store each persistent VM on its own mounted APFS volume. On EC2 Mac, attach a separate EBS volume to the host for each guest and follow the [two-volume guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.0/docs/ec2-storage.md).

- Create a guest with `spook create dev --storage /Volumes/Dev`. Its boot disk, platform files and snapshots stay together.
- Preview a move from the primary library with `spook --dry-run storage move dev --storage /Volumes/Dev`. A confirmed move keeps the original files for rollback.
- Use `spook storage detach dev --yes` to preserve a stopped guest and `spook storage attach dev --storage /Volumes/Dev` to register it again. **`spook rm` deletes the guest and its local snapshots.**
- Check `spook ps -a` and `spook inspect dev` for missing storage. The daemon checks the expected APFS volume UUID and leaves other guests manageable.

Upgrade the CLI and daemon together. Existing guests stay in place. Named data disks and shared folders remain separate. The operator manages EBS attachment and backups. Local APFS and Mac platform file tests passed with a simulated runtime. Live EC2 recovery still needs verification.

### Verify a CI-built download

Use a current [GitHub CLI](https://cli.github.com/manual/gh_attestation_verify). Download the artifact and `Spooktacular-0.5.0.sigstore.json` from the same release into an empty directory. Run this there. No GitHub login or token is required. The public tag lookup and initial trust data download need network access.

```sh
version=0.5.0
commit=$(curl -fsSL -H 'Accept: application/vnd.github.sha' \
  "https://api.github.com/repos/Spooky-Labs/spooktacular/commits/v$version") &&
gh attestation verify "Spooktacular-$version-macos-arm64.pkg" \
  --bundle "Spooktacular-$version.sigstore.json" \
  --repo Spooky-Labs/spooktacular \
  --signer-workflow Spooky-Labs/spooktacular/.github/workflows/release.yml \
  --source-ref "refs/tags/v$version" --source-digest "${commit:?Missing tag commit}"
```

The same bundle covers the ZIP and the three recipe JSON files. Substitute the filename to check each download. If you already have an independently trusted full commit SHA, set `commit` to that SHA instead of looking up the tag. Stop if either command fails.

[EC2 Mac retest checklist](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.0/docs/ec2-retest.md)

### Install on a clean Mac

Follow the [Homebrew and package guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.0/docs/homebrew.md) for the Spooky Labs tap. For a direct install, download the `.pkg` and its `.pkg.sha256` file into an empty directory. Run the following there and finish the installation in Installer.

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

[Quick start](https://github.com/Spooky-Labs/spooktacular#quick-start) · [Manual](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.0/docs/spook.1) · [Changes since v0.4.5](https://github.com/Spooky-Labs/spooktacular/compare/v0.4.5...v0.5.0)
