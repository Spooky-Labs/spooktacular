## Spooktacular 0.11.1 for Apple Silicon

**Suspend warning. Use `spook suspend` only on disposable test guests.** On macOS 27.3, the VM process can exit unexpectedly during suspend and lose unsaved work. This release adds checks and diagnostics. The cause remains under investigation.

For a short break, use `spook pause NAME`. The guest keeps its memory and slot. To free capacity, save your work inside the guest, run `spook stop NAME` and confirm `stopped` in `spook ps -a`.

### What’s new

- The daemon checks whether macOS supports saving the VM configuration before pausing. Inspect a running macOS guest with `spook inspect NAME`. A true `saveRestoreConfigurationSupported` result cannot predict a process crash.
- `spook logs NAME` now shows the stages of a suspend or restore. If the VM exits during a save, the daemon clears partial output and reports the failure.
- Fixed addresses survive changes between shared, host-only and restricted networking unless you specify a new address. Create previews catch incompatible dedicated storage. Invalid policy transports now identify the field and exit 2.

### Setup and prerequisites

Use an Apple Silicon Mac with macOS 27 or later. Drain enrolled hosts. Resume any existing saved guests under the original service account, save work and shut down cleanly. Back up the library and run `spook doctor --upgrade` before installing. Install the signed package or run `brew update` and `brew upgrade --cask spooktacular`. Verify 0.11.1 with `spook --version` and `spook service status`.

Use an idle test host and disposable persistent macOS guests in the default local library. Complete first boot. Use shared networking or no NIC, no extra volumes or shares, and sufficient space for guest RAM and disk writes. Keep the signed system service in place.

### Testing focus areas

| Scenario | Try this | Expected result |
| --- | --- | --- |
| Configuration | Inspect a running test guest before any suspend attempt. | Record the support field. If false or absent, skip disk suspend. |
| In-memory control | Pause and resume a disposable guest. | The same guest process survives. The paused guest retains its slot. |
| Disk suspend, isolated test only | Follow the [suspend checklist](https://github.com/Spooky-Labs/spooktacular/blob/v0.11.1/Documentation/Testing/EC2Retest.md#test-disk-suspend-on-a-disposable-guest) once on an eligible test guest. Stop at the first failure. | Only a suspended VM releases its slot on success. After resume the original process and memory marker must survive. |
| Fixed IP | Switch a stopped VM with a custom reservation from shared to host-only. | The full address survives. A supplied replacement takes precedence. |
| Dedicated volume | Preview a create with dedicated storage and dual, private or restricted networking. | The preview refuses the combination before creating files. |
| Policy errors | Set a transport to `icmp` in an otherwise valid policy. | The CLI names the field, suggests TCP or UDP and exits 2. |

If a guest stops unexpectedly, collect the final state and last stage with `spook inspect NAME` and `spook logs NAME --since 10m` before recovery. Keep crash reports private. Do not retry automatically, discard memory or cold boot to make the test pass.

### Known issues

Disk suspend remains experimental. A successful configuration check cannot guarantee that the VM survives a save. Restore requires the original Mac, service account and compatible configuration. A host update can invalidate a save.

Restricted mode filters guest traffic. The Mac can also reach a declared service directly at the guest IP and matching port. A loopback bind limits where the forwarder listens. See the [networking guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.11.1/Documentation/Guides/GuestAccess.md#choose-a-guest-network).

### How to report feedback

[Search existing issues](https://github.com/Spooky-Labs/spooktacular/issues) or [report a bug](https://github.com/Spooky-Labs/spooktacular/issues/new?template=bug.yml). Include host and guest builds, service account type, network mode, disk layout, preflight result, last operation stage, exit status and final state. Omit identities, addresses, secrets, raw logs, crash reports and VM files. [Report security issues privately](https://github.com/Spooky-Labs/spooktacular/security/advisories/new).

### Verify a CI-built download

Use a current [GitHub CLI](https://cli.github.com/manual/gh_attestation_verify). Download the artifact and `Spooktacular-0.11.1.sigstore.json` from the same release into an empty directory. Run this there. No GitHub login or token is required. The public tag lookup and initial trust data download need network access.

```sh
version=0.11.1
commit=$(curl -fsSL -H 'Accept: application/vnd.github.sha' \
  "https://api.github.com/repos/Spooky-Labs/spooktacular/commits/v$version") &&
gh attestation verify "Spooktacular-$version-macos-arm64.pkg" \
  --bundle "Spooktacular-$version.sigstore.json" \
  --repo Spooky-Labs/spooktacular \
  --signer-workflow Spooky-Labs/spooktacular/.github/workflows/release.yml \
  --source-ref "refs/tags/v$version" --source-digest "${commit:?Missing tag commit}"
```

If you already have an independently trusted full commit SHA, set `commit` to that SHA instead of looking up the tag. Stop if either command fails.

### Install on a clean Mac

Follow the [Homebrew and package guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.11.1/Documentation/Reference/Homebrew.md) for the Spooky Labs tap. For a direct install, download the `.pkg` and its `.pkg.sha256` file into an empty directory. Run the following there and finish the installation in Installer.

```sh
shasum -a 256 -c Spooktacular-*.pkg.sha256 && open Spooktacular-*.pkg
```

On the first direct package install, run the setup command as the existing Mac user who will manage the VMs. Homebrew sets up the service automatically.

```sh
sudo /bin/bash /Applications/Spooktacular.app/Contents/Resources/service-control configure "$USER"
spook service status
man spook
```

[Quick start](https://github.com/Spooky-Labs/spooktacular/tree/v0.11.1#quick-start) · [Manual](https://github.com/Spooky-Labs/spooktacular/blob/v0.11.1/Installer/Resources/spook.1) · [Changes since v0.11.0](https://github.com/Spooky-Labs/spooktacular/compare/v0.11.0...v0.11.1)
