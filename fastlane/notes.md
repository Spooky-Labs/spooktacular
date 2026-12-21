## Spooktacular 0.7.0 for Apple Silicon

Use one Bash script to prepare a fresh virtual Mac. **This release removes `spook environment` and the `run oci://…` shortcut.** Follow the [migration guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.7.0/docs/migration.md) before upgrading automation.

### What’s new

- Stage a script with `spook create build --user builder --user-data ./setup.sh`, then boot with `spook run build`. The guest runs the script once as root. The new `SPOOK_GUEST_USER` variable identifies the initial guest account.
- [GitHub Actions and GitLab examples](https://github.com/Spooky-Labs/spooktacular/tree/v0.7.0/examples) switch to that user before downloading software, verify the checksum and check the runner version. Register separately.
- The CLI no longer builds, inspects, pushes or pulls JSON recipes. New releases omit recipe downloads and OCI images. Earlier releases retain their original assets.

### Setup and prerequisites

Use an Apple Silicon host with macOS 27 or later. Review inherited recipe steps and turn them into a trusted script before upgrading. Move any registry verification to your own pipeline. Stop guests and back up stopped VMs. Install the matching CLI and service, then confirm `spook --version` and `spook service status` both show 0.7.0.

Use disposable fresh macOS guests or unbooted templates. Staging requires host administrator authorization. Keep runner tokens out of scripts, templates and logs.

### Testing focus areas

| Scenario | Try this | Expected result |
| --- | --- | --- |
| First boot | [Stage a script with Remote Login disabled](https://github.com/Spooky-Labs/spooktacular/blob/v0.7.0/docs/ec2-retest.md#stage-a-guest-script-without-ssh) and boot twice. | The guest records one result. Restarting does not repeat the job. |
| Runner ownership | [Test both scripts](https://github.com/Spooky-Labs/spooktacular/blob/v0.7.0/docs/ec2-retest.md#runner-scripts-and-error-handling) on separate guests with a custom login. | The login owns the runner files. The version check passes and neither runner registers itself. |
| Checksum failure | Change one checksum digit in a disposable copy and create a fresh guest. | Installation fails before the runner is unpacked or executed. A clean guest with the original script succeeds. |
| Removed commands | Compare `spook ps -a` before and after `spook environment run old.json --name unused`. | The CLI rejects the command and the inventory is unchanged. |
| Offline keys | [Stage a public key](https://github.com/Spooky-Labs/spooktacular/blob/v0.7.0/docs/ec2-retest.md#verify-offline-public-keys) alongside a script with Remote Login enabled. | Your client can log in with the authorized key. Unrelated keys fail. |

#### Optional storage comparison

On a disposable volume, follow the [AWS benchmark guide](https://spooktacular.io/docs/documentation/spooktacular/benchmarking/). Keep the first write separate from later trials. Compare fresh files and rewrites at a fixed interval after boot. Time creation, writes, flush and close separately before attributing a delay to storage.

### Known issues

- `spook run` confirms VM startup. An IP reservation alone cannot tell you whether setup finished. Check `/private/var/db/com.spooktacular.user-data/exit-code` as root inside the guest or have the script report back to CI.
- An interruption after the guest claims a first-boot job can leave no result. Use a fresh clone for a clean retry.
- Native shutdown may need confirmation in the guest. Check `spook ps -a` before retrying. Stopping an ephemeral guest removes it.

### How to report feedback

[Search existing issues](https://github.com/Spooky-Labs/spooktacular/issues) or [report a bug](https://github.com/Spooky-Labs/spooktacular/issues/new?template=bug.yml). Include the release, host and guest OS versions, session type, sanitized command, exit status, expected and actual results, and final VM state. Keep credentials, addresses, identifiers, raw logs and benchmark data private. [Report security issues privately](https://github.com/Spooky-Labs/spooktacular/security/advisories/new).

### Verify a CI-built download

Use a current [GitHub CLI](https://cli.github.com/manual/gh_attestation_verify). Download the artifact and `Spooktacular-0.7.0.sigstore.json` from the same release into an empty directory. Run this there. No GitHub login or token is required. The public tag lookup and initial trust data download need network access.

```sh
version=0.7.0
commit=$(curl -fsSL -H 'Accept: application/vnd.github.sha' \
  "https://api.github.com/repos/Spooky-Labs/spooktacular/commits/v$version") &&
gh attestation verify "Spooktacular-$version-macos-arm64.pkg" \
  --bundle "Spooktacular-$version.sigstore.json" \
  --repo Spooky-Labs/spooktacular \
  --signer-workflow Spooky-Labs/spooktacular/.github/workflows/release.yml \
  --source-ref "refs/tags/v$version" --source-digest "${commit:?Missing tag commit}"
```

The same bundle covers the ZIP. Substitute the ZIP filename to verify it. If you already have an independently trusted full commit SHA, set `commit` to that SHA instead of looking up the tag. Stop if either command fails.

### Install on a clean Mac

Follow the [Homebrew and package guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.7.0/docs/homebrew.md) for the Spooky Labs tap. For a direct install, download the `.pkg` and its `.pkg.sha256` file into an empty directory. Run the following there and finish the installation in Installer.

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

[Quick start](https://github.com/Spooky-Labs/spooktacular/tree/v0.7.0#quick-start) · [Manual](https://github.com/Spooky-Labs/spooktacular/blob/v0.7.0/docs/spook.1) · [Changes since v0.6.0](https://github.com/Spooky-Labs/spooktacular/compare/v0.6.0...v0.7.0)
