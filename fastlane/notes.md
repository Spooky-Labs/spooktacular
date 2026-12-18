## Spooktacular 0.5.5 for Apple Silicon

Stop all guests and finish pending operations before upgrading. Update the CLI and service together.

### Wait for a verified SSH login in CI

On a provisioned VM, use `spook wait build --authenticated --timeout 120` to confirm that the job can sign in and run `true`. For a stopped VM use `spook run build --wait-authenticated`. To reboot a persistent guest use `spook restart build --wait-authenticated`.

- The operator’s OpenSSH client opens a fresh connection with strict host verification. The check requires a trusted host key and credentials available to the job. It skips the separate greeting probe.
- The CLI retries recognized startup connection errors within the timeout. It rejects a different VM boot and stops on trust or login errors. After a failed start or restart, check `spook ps -a` before retrying.
- Plain `--wait` still checks the greeting. Keep the existing first-boot and key rotation steps. Use `spook wait build --https github.com` to check outbound HTTPS separately.

This release leaves macOS privacy settings unchanged. Verify unattended access in the job’s own session after logout and after reboot.

### Verify a CI-built download

Use a current [GitHub CLI](https://cli.github.com/manual/gh_attestation_verify). Download the artifact and `Spooktacular-0.5.5.sigstore.json` from the same release into an empty directory. Run this there. No GitHub login or token is required. The public tag lookup and initial trust data download need network access.

```sh
version=0.5.5
commit=$(curl -fsSL -H 'Accept: application/vnd.github.sha' \
  "https://api.github.com/repos/Spooky-Labs/spooktacular/commits/v$version") &&
gh attestation verify "Spooktacular-$version-macos-arm64.pkg" \
  --bundle "Spooktacular-$version.sigstore.json" \
  --repo Spooky-Labs/spooktacular \
  --signer-workflow Spooky-Labs/spooktacular/.github/workflows/release.yml \
  --source-ref "refs/tags/v$version" --source-digest "${commit:?Missing tag commit}"
```

The same bundle covers the ZIP and the three recipe JSON files. Substitute the filename to check each download. If you already have an independently trusted full commit SHA, set `commit` to that SHA instead of looking up the tag. Stop if either command fails.

[EC2 Mac retest checklist](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.5/docs/ec2-retest.md)

### Install on a clean Mac

Follow the [Homebrew and package guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.5/docs/homebrew.md) for the Spooky Labs tap. For a direct install, download the `.pkg` and its `.pkg.sha256` file into an empty directory. Run the following there and finish the installation in Installer.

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

[Quick start](https://github.com/Spooky-Labs/spooktacular#quick-start) · [Manual](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.5/docs/spook.1) · [Changes since v0.5.4](https://github.com/Spooky-Labs/spooktacular/compare/v0.5.4...v0.5.5)
