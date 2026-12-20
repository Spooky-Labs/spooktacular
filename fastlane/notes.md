## Spooktacular 0.5.7 for Apple Silicon

Install an SSH public key on a new virtual Mac before its first boot. The guest reads the key directly from disk.

### What’s new

- `spook create worker --user builder --ssh-key ~/.ssh/id_ed25519.pub --offline-keys` authorizes a public key without a guest login or a startup job. Omit `--offline-keys` for the existing first-boot SSH flow.
- Add `--user-data ./setup.sh` to run a separate first-boot script. The script cleans up its own files separately from the key.
- Capture your template first. Spooktacular refuses to turn a VM with offline keys into a template so future clones cannot inherit those grants.

### Setup and prerequisites

Stop guests and finish pending work before upgrading. Confirm `spook --version` and `spook service status` both report 0.5.7. Use an Apple Silicon Mac running macOS 27 or later, a fresh macOS restore or unbooted template, and disposable keys. Leave Remote Login enabled. The host operator needs disk access and sudo for the signed writer. See [EC2 Mac setup](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.7/Documentation/SpookCore.docc/AWS.md#give-an-operator-ssh-access-before-guest-boot).

### Testing focus areas

| Scenario | Try this | Expected result |
| --- | --- | --- |
| First login | Follow the [offline key test](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.7/docs/ec2-retest.md#verify-offline-public-keys). Boot with plain `spook run worker`, verify the server fingerprint and try two different keys separately. | Only the authorized key works. The home file has no staged copy. |
| Restart and revocation | Boot again, verify access, then remove the managed grant while keeping a recovery session open. | The key survives reboot. New connections fail after revocation unless another file authorizes the key. |
| Guest script | Combine offline keys with a first-boot script and boot twice. | The script runs once. The key works on both boots. |
| Isolation | Create a second guest from the original template. Attempt to capture a template from the keyed VM. | The sibling has no new grant. Template capture from the keyed guest fails. |
| Invalid inputs | Try `--no-remote-login`, a booted template or a missing public key. | Creation fails without registering a VM. |
| Compatibility | Create a separate guest with `--ssh-key` alone. | First boot still installs the key over SSH. |

[Compare service accounts](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.7/docs/ec2-retest.md#compare-the-service-accounts) separately from any changes to host privacy settings. Leave the Ethernet exception off for the guest script test.

#### Optional storage comparison

On a disposable dedicated volume, follow the [AWS benchmark guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.7/Documentation/SpookCore.docc/Benchmarking.md). Compare a stopped guest’s backing volume from the host with the guest’s own filesystem after boot. Keep all three 4 GiB write timings in order, including the first. Record time since boot, volume origin and throughput settings. Compare an immediate run with a separate boot after a fixed idle interval.

If the first trial is slower, compare fresh files with rewrites of the same file. Time file creation, the first write, remaining writes, final `fsync` and close separately when instrumenting the workload. The guide’s aggregate rate cannot identify a slow first write. Keep durability settings and EBS provisioning unchanged.

#### Optional Ethernet policy comparison

Consider this only for a reproducible Local Network denial of the **greeting** check, for example during provisioning before credentials are available. Skip it for routine authenticated CI. Apple’s Ethernet exception affects every program reaching the selected address on applicable interfaces. Whether it applies to a VM’s virtual route needs testing.

With administrator approval on a disposable host, follow the [controlled comparison and rollback](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.7/docs/ec2-retest.md#optional-ethernet-policy-comparison). Keep a second guest as a control and restore the original settings afterward.

### Known issues

- Live verification of offline keys is pending. Before rollout, use a disposable guest to check first login, rejection of an unrelated key, access after a cold boot and revocation.

- Offline placement authorizes a client key. You still set the guest password at first boot and verify its host key before using batch login. For first-boot scripts use `create --user-data` instead of `run --setup` with offline keys.
- Removing a key from the home file leaves a separate offline grant active. [Revoke the managed key](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.7/Documentation/SpookCore.docc/GuestAccess.md#install-a-public-key-before-boot) inside the guest. Restoring an earlier snapshot can restore access.

- VM startup does not report script completion. Inspect `/private/var/db/com.spooktacular.user-data/exit-code` as root in the guest. The job waits about three minutes for the account and records 75 on timeout. Scripts must handle network readiness themselves.
- A power loss after the job claims its directory can leave no result. Recreate from a clean base to retry. A copy taken before the first attempt can run the script again.

- A job can lose access to a forwarded SSH agent at logout. Verify credentials in the job’s actual session.
- Local Network privacy can still block the greeting even when batch login succeeds. Plain `wait` and the greeting check in `doctor --guest` can still report a denial. For a provisioned guest use `spook wait worker --authenticated`.
- A failed wait can leave the VM running. Check `spook ps -a` before retrying a start or restart.

### How to report feedback

[Search existing issues](https://github.com/Spooky-Labs/spooktacular/issues) or [report a bug](https://github.com/Spooky-Labs/spooktacular/issues/new?template=bug.yml). Include the release, host and guest OS versions, session type, sanitized command, exit status, expected and actual results, and final VM state. Keep credentials, addresses, identifiers, raw logs and benchmark data private. [Report security issues privately](https://github.com/Spooky-Labs/spooktacular/security/advisories/new).

### Verify a CI-built download

Use a current [GitHub CLI](https://cli.github.com/manual/gh_attestation_verify). Download the artifact and `Spooktacular-0.5.7.sigstore.json` from the same release into an empty directory. Run this there. No GitHub login or token is required. The public tag lookup and initial trust data download need network access.

```sh
version=0.5.7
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

Follow the [Homebrew and package guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.7/docs/homebrew.md) for the Spooky Labs tap. For a direct install, download the `.pkg` and its `.pkg.sha256` file into an empty directory. Run the following there and finish the installation in Installer.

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

[Quick start](https://github.com/Spooky-Labs/spooktacular#quick-start) · [Manual](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.7/docs/spook.1) · [Changes since v0.5.6](https://github.com/Spooky-Labs/spooktacular/compare/v0.5.6...v0.5.7)
