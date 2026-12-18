## Spooktacular 0.5.3 for Apple Silicon

Stop all guests and finish pending operations before upgrading. Update the CLI and service together. The new greeting check requires the matching service.

### SSH readiness for unattended jobs

- `spook wait build` and `spook run build --wait` ask `spookd` to read the running guest’s SSH greeting. A greeting confirms the server answered. It does not confirm login.
- `spook doctor --guest build --json` reports the service’s greeting check and the operator’s batch SSH login separately. If the greeting fails, doctor still tries login for the same running guest. A failed check returns exit code 3.
- `spook wait build --https github.com --timeout 120` uses verified OpenSSH directly. It retries transient connection failures during startup and stops on host key or authentication errors.

Replace `build` with your VM name. Run these checks in the job’s actual launch context. The operator still needs a trusted guest host key and access to the SSH credentials after logout.

This patch also changes how the daemon tracks guest sessions, reserves disks during startup and validates storage during migration.

### Verify a CI-built download

Use a current [GitHub CLI](https://cli.github.com/manual/gh_attestation_verify). Download the artifact and `Spooktacular-0.5.3.sigstore.json` from the same release into an empty directory. Run this there. No GitHub login or token is required. The public tag lookup and initial trust data download need network access.

```sh
version=0.5.3
commit=$(curl -fsSL -H 'Accept: application/vnd.github.sha' \
  "https://api.github.com/repos/Spooky-Labs/spooktacular/commits/v$version") &&
gh attestation verify "Spooktacular-$version-macos-arm64.pkg" \
  --bundle "Spooktacular-$version.sigstore.json" \
  --repo Spooky-Labs/spooktacular \
  --signer-workflow Spooky-Labs/spooktacular/.github/workflows/release.yml \
  --source-ref "refs/tags/v$version" --source-digest "${commit:?Missing tag commit}"
```

The same bundle covers the ZIP and the three recipe JSON files. Substitute the filename to check each download. If you already have an independently trusted full commit SHA, set `commit` to that SHA instead of looking up the tag. Stop if either command fails.

[EC2 Mac retest checklist](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.3/docs/ec2-retest.md)

### Install on a clean Mac

Follow the [Homebrew and package guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.3/docs/homebrew.md) for the Spooky Labs tap. For a direct install, download the `.pkg` and its `.pkg.sha256` file into an empty directory. Run the following there and finish the installation in Installer.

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

[Quick start](https://github.com/Spooky-Labs/spooktacular#quick-start) · [Manual](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.3/docs/spook.1) · [Changes since v0.5.2](https://github.com/Spooky-Labs/spooktacular/compare/v0.5.2...v0.5.3)
