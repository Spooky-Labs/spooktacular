## Spooktacular 0.10.0 for Apple Silicon

Build a VM template on one Mac, publish it to a private OCI registry and start an independent copy on another Mac. Pin the digest in CI so every job starts from the image you reviewed.

### What’s new

- Use `spook image push`, `image inspect` and `image pull` to publish a template, check its size and import it. Pass the same reference to `spook create --from`.
- Transfers process two layers at a time by default. A retried pull verifies and reuses completed layers still in the local cache. Use `spook image cache` and `image prune` to manage disk use.
- Enrolled Macs can report resource usage and optional network and EC2 inventory. Operators can approve local templates for cluster launches.

### Setup and prerequisites

Use compatible Apple Silicon Macs on macOS 27 or later. Drain enrolled hosts, stop guests and back up their disks. On v0.9.0, run `spook doctor --upgrade` before upgrading. For Homebrew, run `brew update` then `brew upgrade --cask spooktacular`. Check that the CLI and service both report 0.10.0.

For the [registry walkthrough](https://github.com/Spooky-Labs/spooktacular/blob/v0.10.0/Documentation/Guides/Registry.md), install ORAS 1.3 or later on both Macs. Give the publisher read/write access and the receiver read access to a private TLS registry. Allow space for the archive and import. Use a clean, unbooted image you have permission to distribute. Leave out credentials, scripts and private data.

### Testing focus areas

| Scenario | Try this | Expected result |
| --- | --- | --- |
| Two physical Macs | Publish a full-size template. On a second Mac with an empty cache, inspect and pull the trusted digest, then create and boot the disposable clone in the walkthrough. | The first pull reports `cached: false`. The clone has the approved `machine.imageDigest` and its own instance ID and MAC address. |
| Graceful shutdown | Save your work. Run `spook stop worker` without `--force`. Check for a prompt inside macOS and follow `spook ps -a` until shutdown completes. | The command acknowledges the request. Record whether confirmation was needed. After shutdown, the ephemeral clone disappears and the imported template remains. |
| Interrupted download | On a fresh receiver, interrupt a pull after several layers complete. Check `spook image cache`, then retry the same digest. | No partial template is registered. Retained layers are verified and reused. The completed clone boots. |
| Pin versus tag | After import, disconnect from the registry. Repeat the pinned pull with `--json`, then try its tag. | The pin reports `cached: true`. The tag needs the registry to resolve its current digest. |
| Transfer limits | Compare equivalent cold pulls with `SPOOK_OCI_CONCURRENCY` set to 1, 2 and 4. Try 0 separately. | All valid settings produce the same digest. The CLI rejects 0. Record wall time separately from logical archive throughput. |
| Image safety | Try publishing a disposable template with a recorded offline SSH key to a new private test tag. Use a throwaway public key. | Export is refused even with `--allow-prepared`. No tag appears. |
| Cleanup | Preview `spook image prune`. Add `--yes` only on a disposable cache. | Selected chunks disappear. Imported templates, clones and Apple restore images remain. |
| Upgrade | Compare `spook ps -a` and the service account before and after the upgrade. | Guests and account settings are preserved. Standalone Macs stay unenrolled. |

For the optional [Server preview](https://github.com/Spooky-Labs/spooktacular/blob/v0.10.0/Documentation/Testing/ServerTesting.md), upgrade Server to v0.2.0 first, then connect matching hosts and Desktop. Verify viewer access, review a launch as an operator, then pause a target Mac before submitting. The stale plan should require a new preview.

### Known issues

OCI support uses Spooktacular’s VM format. Tart and container images cannot be imported directly. Snapshots, extra data disks and host shares stay on the source Mac. Verify the publisher independently. A digest checks content integrity.

The local layer cache defaults to 8 GiB and can contain guest data. Setting `SPOOK_OCI_CACHE_GIB=0` disables reuse and new cache writes. Existing chunks remain until removed. For Server launches, import the pinned template and approve its local identity on every eligible host first.

### How to report feedback

[Search existing issues](https://github.com/Spooky-Labs/spooktacular/issues) or [report a bug](https://github.com/Spooky-Labs/spooktacular/issues/new?template=bug.yml). Include the release, host and guest OS versions, session type, sanitized command, exit status, expected and actual results, and final VM state. Keep credentials, addresses, identifiers, raw logs and benchmark data private. [Report security issues privately](https://github.com/Spooky-Labs/spooktacular/security/advisories/new).

### Verify a CI-built download

Use a current [GitHub CLI](https://cli.github.com/manual/gh_attestation_verify). Download the artifact and `Spooktacular-0.10.0.sigstore.json` from the same release into an empty directory. Run this there. No GitHub login or token is required. The public tag lookup and initial trust data download need network access.

```sh
version=0.10.0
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

Follow the [Homebrew and package guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.10.0/Documentation/Reference/Homebrew.md) for the Spooky Labs tap. For a direct install, download the `.pkg` and its `.pkg.sha256` file into an empty directory. Run the following there and finish the installation in Installer.

```sh
shasum -a 256 -c Spooktacular-*.pkg.sha256 && open Spooktacular-*.pkg
```

On the first direct package install, run the setup command as the existing Mac user who will manage the VMs. Homebrew sets up the service automatically.

```sh
sudo /bin/bash /Applications/Spooktacular.app/Contents/Resources/service-control configure "$USER"
spook service status
man spook
```

[Quick start](https://github.com/Spooky-Labs/spooktacular/tree/v0.10.0#quick-start) · [Manual](https://github.com/Spooky-Labs/spooktacular/blob/v0.10.0/Installer/Resources/spook.1) · [Changes since v0.9.0](https://github.com/Spooky-Labs/spooktacular/compare/v0.9.0...v0.10.0)
