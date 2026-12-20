## Spooktacular 0.5.6 for Apple Silicon

Run a Bash script inside a fresh macOS VM on its first boot, even with Remote Login disabled.

### What’s new

- `spook create worker --user-data ./setup.sh --no-remote-login` stages a trusted script on a new guest disk. Start the VM with `spook run worker` and set its administrator password. The guest runs the script as root after the account and home directory appear.
- When macOS denies both SSH greeting checks during key installation or clone key rotation, the CLI can check SSH availability with OpenSSH without sending credentials. Provisioning still verifies the guest identity and stops if the VM boot changes.

### Setup and prerequisites

Stop guests and finish pending operations before upgrading. Check that `spook --version` and `spook service status` both report 0.5.6. Use a disposable guest on an Apple Silicon Mac running macOS 27 or later.

For the script test, use a fresh restore or a template captured before first boot. Choose a nonempty UTF-8 file up to 1 MiB without NUL bytes or secrets. The host’s signed writer needs sudo during creation. For headless jobs the registered operator must be able to authorize it without a prompt. See [EC2 Mac setup](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.6/Documentation/SpookCore.docc/AWS.md#run-a-guest-script-without-ssh).

### Testing focus areas

| Scenario | Try this | Expected result |
| --- | --- | --- |
| First boot without SSH | Use the [guest script probe](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.6/docs/ec2-retest.md#stage-a-guest-script-without-ssh) with Remote Login disabled. Boot the same disk twice. | One invocation as guest root, exit code 0 and no remaining launch job or script. |
| Script failure | Add `exit 42` to the probe and create a new guest from an unbooted template. Reboot the child. | The guest records 42 and skips the second invocation. The template stays unchanged. |
| Rejected input | Try an empty file, then a valid script with a template captured after first boot. | Both operations fail without registering a new VM. Check `spook ps -a` before retrying. |
| Host authorization | On a disposable host where the operator needs a sudo prompt, create a guest with `--user-data` and `--no-input`. | Creation fails without prompting or publishing a VM. Check for a remaining attachment before retrying. |
| Unattended SSH provisioning | On a trusted network, [install a first login key and rotate a prepared clone’s host keys](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.6/docs/ec2-retest.md#exercise-unattended-provisioning) after logout. | With both greeting probes denied, the CLI reports the OpenSSH check. A verified login succeeds with valid credentials. An untrusted template key still stops rotation. |

[Compare service accounts](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.6/docs/ec2-retest.md#compare-the-service-accounts) separately from any changes to host privacy settings. Leave the Ethernet exception off for the guest script test.

#### Optional storage comparison

On a disposable dedicated volume, follow the [AWS benchmark guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.6/Documentation/SpookCore.docc/Benchmarking.md). Compare a stopped guest’s backing volume from the host with the guest’s own filesystem after boot. Keep all three 4 GiB write timings in order, including the first. Record time since boot, volume origin and throughput settings. Compare an immediate run with a separate boot after a fixed idle interval.

If the first trial is slower, compare fresh files with rewrites of the same file. Time file creation, the first write, remaining writes, final `fsync` and close separately when instrumenting the workload. The guide’s aggregate rate cannot identify a slow first write. Keep durability settings and EBS provisioning unchanged.

#### Optional Ethernet policy comparison

Consider this only for a reproducible Local Network denial of the **greeting** check, for example during provisioning before credentials are available. Skip it for routine authenticated CI. Apple’s Ethernet exception affects every program reaching the selected address on applicable interfaces. Whether it applies to a VM’s virtual route needs testing.

With administrator approval on a disposable host, follow the [controlled comparison and rollback](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.6/docs/ec2-retest.md#optional-ethernet-policy-comparison). Keep a second guest as a control and restore the original settings afterward.

### Known issues

- VM startup does not report script completion. Inspect `/private/var/db/com.spooktacular.user-data/exit-code` as root in the guest. The job waits about three minutes for the account and records 75 on timeout. Scripts must handle network readiness themselves.
- A power loss after the job claims its directory can leave no result. Recreate from a clean base to retry. A copy taken before the first attempt can run the script again.

- A job can lose access to a forwarded SSH agent at logout. Verify credentials in the job’s actual session.
- Local Network privacy can still block the greeting even when batch login succeeds. Plain `wait` and the greeting check in `doctor --guest` can still report a denial. For a provisioned guest use `spook wait worker --authenticated`.
- A failed wait can leave the VM running. Check `spook ps -a` before retrying a start or restart.

### How to report feedback

[Search existing issues](https://github.com/Spooky-Labs/spooktacular/issues) or [report a bug](https://github.com/Spooky-Labs/spooktacular/issues/new?template=bug.yml). Include the release, host and guest OS versions, session type, sanitized command, exit status, expected and actual results, and final VM state. Keep credentials, addresses, identifiers, raw logs and benchmark data private. [Report security issues privately](https://github.com/Spooky-Labs/spooktacular/security/advisories/new).

### Verify a CI-built download

Use a current [GitHub CLI](https://cli.github.com/manual/gh_attestation_verify). Download the artifact and `Spooktacular-0.5.6.sigstore.json` from the same release into an empty directory. Run this there. No GitHub login or token is required. The public tag lookup and initial trust data download need network access.

```sh
version=0.5.6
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

Follow the [Homebrew and package guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.6/docs/homebrew.md) for the Spooky Labs tap. For a direct install, download the `.pkg` and its `.pkg.sha256` file into an empty directory. Run the following there and finish the installation in Installer.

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

[Quick start](https://github.com/Spooky-Labs/spooktacular#quick-start) · [Manual](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.6/docs/spook.1) · [Changes since v0.5.5](https://github.com/Spooky-Labs/spooktacular/compare/v0.5.5...v0.5.6)
