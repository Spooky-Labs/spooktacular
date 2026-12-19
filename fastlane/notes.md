## Spooktacular 0.5.5 for Apple Silicon

Wait for a verified SSH login before starting a CI build. The job runs a fresh SSH command against the same VM boot, using its own credentials.

### What’s new

- Use `spook wait build --authenticated` on a running VM. For a stopped VM or a reboot, use `run --wait-authenticated` or `restart --wait-authenticated`.
- OpenSSH checks the trusted host key and runs `true` without prompting. The CLI retries recognized startup connection errors within the timeout and rejects a different VM boot.
- Plain `--wait` still checks the SSH greeting. Check outbound connectivity separately with `spook wait build --https github.com`.

### Setup and prerequisites

Stop all guests and finish pending operations before upgrading. Update the CLI and service together. Check `spook --version` and `spook service status`.

Use a disposable persistent VM on an Apple Silicon host running macOS 27 or later. Substitute its name for `build`. Complete first boot, enable Remote Login and verify the SSH host key before testing. The registered operator needs credentials available to the job after logout. Leave host privacy settings unchanged.

### Testing focus areas

| Scenario | Try this | Expected result |
| --- | --- | --- |
| Cold start | With the VM stopped, run `spook run build --wait-authenticated --timeout 120` followed by `spook exec build --no-input --timeout 15 -- true`. | Both commands exit 0 without a prompt. |
| Detached job | Run `spook wait build --authenticated --timeout 120` in the job after the initiating SSH session closes. Repeat after a planned host reboot and guest start. | Login works with the job’s own credentials. Compare the separate greeting and login checks in `spook doctor --guest build --json`. |
| Missing credentials | Repeat the authenticated wait in an isolated job with the trusted host entry but no login key or agent. Restore the normal job afterward. | Login fails without a password prompt or a new trust entry. |
| Guest replacement | During a pending authenticated wait, stop the disposable VM from another session. Start it again at its original address. | The original wait fails. A new wait can succeed on the new boot. |
| Conflicting flags | With the guest stopped, run `spook run build --wait --wait-authenticated`. | The CLI rejects the flags before starting the guest. |

[Follow the complete EC2 Mac procedure](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.5/docs/ec2-retest.md#verify-authenticated-readiness)

#### Optional storage comparison

On a disposable dedicated volume, follow the [AWS benchmark guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.5/Documentation/SpookCore.docc/Benchmarking.md). Compare a stopped guest’s backing volume from the host with the guest’s own filesystem after boot. Keep all three 4 GiB write timings in order, including the first. Record time since boot, volume origin and throughput settings. Compare an immediate run with a separate boot after a fixed idle interval.

If the first trial is slower, compare fresh files with rewrites of the same file. Time file creation, the first write, remaining writes, final `fsync` and close separately when instrumenting the workload. The guide’s aggregate rate cannot identify a slow first write. Keep durability settings and EBS provisioning unchanged.

#### Optional Ethernet policy comparison

Consider this only for a reproducible Local Network denial of the **greeting** check, for example during provisioning before credentials are available. Skip it for routine authenticated CI. Apple’s Ethernet exception affects every program reaching the selected address on applicable interfaces. Whether it applies to a VM’s virtual route needs testing.

With administrator approval on a disposable host, follow the [controlled comparison and rollback](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.5/docs/ec2-retest.md#optional-ethernet-policy-comparison). Keep a second guest as a control and restore the original settings afterward.

### Known issues

- A job can lose access to a forwarded SSH agent at logout. Verify credentials in the job’s actual session.
- Local Network privacy can still block the greeting even when batch login succeeds. First boot and clone key rotation still use their normal provisioning steps.
- A failed wait can leave the VM running. Check `spook ps -a` before retrying a start or restart.

### How to report feedback

[Search existing issues](https://github.com/Spooky-Labs/spooktacular/issues) or [report a bug](https://github.com/Spooky-Labs/spooktacular/issues/new?template=bug.yml). Include the release, host and guest OS versions, session type, sanitized command, exit status, expected and actual results, and final VM state. Keep credentials, addresses, identifiers, raw logs and benchmark data private. [Report security issues privately](https://github.com/Spooky-Labs/spooktacular/security/advisories/new).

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
