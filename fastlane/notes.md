## Spooktacular 0.6.0 for Apple Silicon

Prepare a virtual Mac before it starts, then let your own tools take over. **This release breaks scripts that use Spooktacular for SSH or readiness checks.** Read the [migration guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.6.0/docs/migration.md) before upgrading.

### What’s new

- Run a guest script once as root with `spook create worker --user-data ./setup.sh --no-remote-login`. For a reviewed macOS recipe, `spook environment run` stages the steps for the initial guest user.
- To use SSH, stage a public key with `--offline-keys --ssh-key FILE.pub` at creation. Get the reserved address with `spook ip NAME`, verify the host key and connect with your client. Return in `spook top` shows the address.
- We removed `spook ssh`, `exec`, `cp`, `wait`, `provision` and the built-in guest probes. Replace `run --wait` and `restart --wait` with an explicit check for your workload, such as runner registration.
- Explore [first boot and storage](https://spooktacular.io/docs/) in the new illustrated handbook. The site builds from Markdown and keeps links to earlier guides working.

### Setup and prerequisites

Use Apple Silicon with macOS 27 or later. Stop guests, finish pending work and back up stopped VMs. Check unbooted VMs for queued SSH keys. The old first-boot key installer is gone. Prepare a fresh clone with offline keys or arrange another way in before upgrading.

Install the CLI and service together. They use XPC protocol v2. As the operator, confirm `spook --version` and `spook service status` both report 0.6.0, then run `spook doctor`. For disk staging, use a fresh macOS guest or an unbooted template and authorize the signed writer with sudo.

### Testing focus areas

| Scenario | Try this | Expected result |
| --- | --- | --- |
| Upgrade | Compare `spook ps -a` before and after the upgrade. Run `spook doctor` as the operator. | Your inventory is intact and the CLI can reach the matching service. |
| First boot | [Stage a script](https://github.com/Spooky-Labs/spooktacular/blob/v0.6.0/docs/ec2-retest.md#stage-a-guest-script-without-ssh) with Remote Login disabled. Boot twice. | The guest records the result once. Restarting leaves it unchanged. |
| Key isolation | [Install a public key](https://github.com/Spooky-Labs/spooktacular/blob/v0.6.0/docs/ec2-retest.md#verify-offline-public-keys) on one fresh clone. Try your own SSH client with that key and an unrelated key. | Only the authorized key works. A sibling clone does not inherit the grant. |
| Unattended jobs | [Start a VM from automation](https://github.com/Spooky-Labs/spooktacular/blob/v0.6.0/docs/ec2-retest.md#check-unattended-operation) and delay the guest’s completion signal. | VM startup succeeds independently. Your job waits for its own signal or times out. |
| Recipes | [Run a reviewed recipe](https://github.com/Spooky-Labs/spooktacular/blob/v0.6.0/docs/ec2-retest.md#recipes-and-error-handling) on a disposable Mac. | The initial guest user runs the recipe. Runner registration remains a separate step. |

#### Optional storage comparison

On a disposable volume, follow the [AWS benchmark guide](https://spooktacular.io/docs/documentation/spooktacular/benchmarking/). Keep the first write separate from later trials. Compare fresh files and rewrites at a fixed interval after boot. Time creation, writes, flush and close separately before attributing a delay to storage.

### Known issues

- `spook run` confirms VM startup. An IP reservation alone cannot tell you whether setup finished. Check `/private/var/db/com.spooktacular.user-data/exit-code` as root inside the guest or have the script report back to CI.
- An interruption after the guest claims a first-boot job can leave no result. Use a fresh clone for a clean retry.
- Native shutdown may need confirmation in the guest. Check `spook ps -a` before retrying. Stopping an ephemeral guest removes it.

### How to report feedback

[Search existing issues](https://github.com/Spooky-Labs/spooktacular/issues) or [report a bug](https://github.com/Spooky-Labs/spooktacular/issues/new?template=bug.yml). Include the release, host and guest OS versions, session type, sanitized command, exit status, expected and actual results, and final VM state. Keep credentials, addresses, identifiers, raw logs and benchmark data private. [Report security issues privately](https://github.com/Spooky-Labs/spooktacular/security/advisories/new).

### Verify a CI-built download

Use a current [GitHub CLI](https://cli.github.com/manual/gh_attestation_verify). Download the artifact and `Spooktacular-0.6.0.sigstore.json` from the same release into an empty directory. Run this there. No GitHub login or token is required. The public tag lookup and initial trust data download need network access.

```sh
version=0.6.0
commit=$(curl -fsSL -H 'Accept: application/vnd.github.sha' \
  "https://api.github.com/repos/Spooky-Labs/spooktacular/commits/v$version") &&
gh attestation verify "Spooktacular-$version-macos-arm64.pkg" \
  --bundle "Spooktacular-$version.sigstore.json" \
  --repo Spooky-Labs/spooktacular \
  --signer-workflow Spooky-Labs/spooktacular/.github/workflows/release.yml \
  --source-ref "refs/tags/v$version" --source-digest "${commit:?Missing tag commit}"
```

The same bundle covers the ZIP and the three recipe JSON files. Substitute the filename to check each download. If you already have an independently trusted full commit SHA, set `commit` to that SHA instead of looking up the tag. Stop if either command fails.

### Install on a clean Mac

Follow the [Homebrew and package guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.6.0/docs/homebrew.md) for the Spooky Labs tap. For a direct install, download the `.pkg` and its `.pkg.sha256` file into an empty directory. Run the following there and finish the installation in Installer.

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

[Quick start](https://github.com/Spooky-Labs/spooktacular/tree/v0.6.0#quick-start) · [Manual](https://github.com/Spooky-Labs/spooktacular/blob/v0.6.0/docs/spook.1) · [Changes since v0.5.7](https://github.com/Spooky-Labs/spooktacular/compare/v0.5.7...v0.6.0)
