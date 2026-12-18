## Spooktacular 0.5.4 for Apple Silicon

Stop all guests and finish pending operations before upgrading. Update the CLI and service together.

### SSH readiness when macOS denies the service Local Network access

In v0.5.3 a denial for `spookd` could make a running guest fail its SSH greeting check. In v0.5.4, `spook` can read the greeting from the operator’s session when the service reports that specific denial. This applies to `wait`, `run --wait`, `restart --wait`, provisioning and guest diagnostics.

- The CLI uses the original timeout, checks the reserved address and rejects a result if the guest restarted. A greeting confirms only that the SSH server answered.
- `spook doctor --guest build --json` reports an advisory when the operator check succeeds. If macOS denies both processes, the greeting fails. Doctor still checks batch login independently for the same running VM.
- `spook wait build --https github.com --timeout 120` continues to use verified OpenSSH directly. Replace `build` with your guest name and run the check in the job’s own session.

The app now includes a Local Network purpose description. The update leaves privacy settings and SSH host key verification unchanged. After a failed start with `--wait`, check `spook ps -a` before retrying.

### Verify a CI-built download

Use a current [GitHub CLI](https://cli.github.com/manual/gh_attestation_verify). Download the artifact and `Spooktacular-0.5.4.sigstore.json` from the same release into an empty directory. Run this there. No GitHub login or token is required. The public tag lookup and initial trust data download need network access.

```sh
version=0.5.4
commit=$(curl -fsSL -H 'Accept: application/vnd.github.sha' \
  "https://api.github.com/repos/Spooky-Labs/spooktacular/commits/v$version") &&
gh attestation verify "Spooktacular-$version-macos-arm64.pkg" \
  --bundle "Spooktacular-$version.sigstore.json" \
  --repo Spooky-Labs/spooktacular \
  --signer-workflow Spooky-Labs/spooktacular/.github/workflows/release.yml \
  --source-ref "refs/tags/v$version" --source-digest "${commit:?Missing tag commit}"
```

The same bundle covers the ZIP and the three recipe JSON files. Substitute the filename to check each download. If you already have an independently trusted full commit SHA, set `commit` to that SHA instead of looking up the tag. Stop if either command fails.

[EC2 Mac retest checklist](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.4/docs/ec2-retest.md)

### Install on a clean Mac

Follow the [Homebrew and package guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.4/docs/homebrew.md) for the Spooky Labs tap. For a direct install, download the `.pkg` and its `.pkg.sha256` file into an empty directory. Run the following there and finish the installation in Installer.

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

[Quick start](https://github.com/Spooky-Labs/spooktacular#quick-start) · [Manual](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.4/docs/spook.1) · [Changes since v0.5.2](https://github.com/Spooky-Labs/spooktacular/compare/v0.5.2...v0.5.4)
