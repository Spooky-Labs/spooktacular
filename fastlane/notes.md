## Spooktacular 0.11.0 for Apple Silicon

Give two VMs their own network on one Mac, restrict a build to approved endpoints, or run a guest with no Ethernet adapter. Existing VMs keep their network settings.

### What’s new

- Choose shared, host-only, private, dual, restricted or no networking. Use [the networking guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.11.0/Documentation/Guides/GuestAccess.md#choose-a-guest-network) to pick a mode and inspect it with `spook network list`.
- Free a macOS slot without closing applications. Use `spook suspend` and `spook resume` on eligible local VMs.
- Enrolled Macs can prepare a pinned OCI template at connector startup and offer approved TCP services through Server. Standalone use still needs no enrollment.

### Setup and prerequisites

Use an Apple Silicon Mac running macOS 27 or later. Drain enrolled hosts, resume and shut down suspended guests, stop other VMs and back up the library. On v0.10.0 run `spook doctor --upgrade`. Install the signed package or run `brew update` and `brew upgrade --cask spooktacular`. Check that both the CLI and service report 0.11.0.

For a cluster, upgrade Server to v0.3.0 first, then the Macs and Desktop 1.0 Beta 5. Use a disposable guest and an isolated network for the following checks.

### Testing focus areas

| Scenario | Try this | Expected result |
| --- | --- | --- |
| Upgrade | Compare `spook ps -a` and reservations before and after installing. | Existing guests and addresses remain intact. |
| No network | Create a VM with `--network none`. Run `spook ip` with its name. | The command exits 3 and network inventory shows no adapter. |
| Private group | Create two members before booting either one. Start both and test a known service between them. | Both guests have distinct addresses and can reach the service. |
| Restricted guest | Allow one public IPv4 endpoint. Try that endpoint and a second destination with no matching rule. | Only the approved connection succeeds. Denied packets appear in the counters. |
| Suspend and resume | Open a document in a persistent local macOS VM with shared NAT. Suspend it, check `spook ps -a`, then resume it. | The suspended guest releases its slot and the document stays open after resume. |
| Placement | Preview a launch, then pause its only eligible Mac before confirming. | The stale plan cannot start a new guest. |

See the [EC2 Mac checklist](https://github.com/Spooky-Labs/spooktacular/blob/v0.11.0/Documentation/Testing/EC2Retest.md) and [Server test guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.11.0/Documentation/Testing/ServerTesting.md) for recovery and enrollment checks.

### Known issues

Bridged networking is unavailable. Private groups trust the Mac and other group members. Restricted mode filters IPv4 addresses and ports and does not inspect application content. Dedicated volumes support shared, host-only or no networking.

Suspend requires the original Mac, local library, shared or disabled networking, and no extra volumes or shares. Resume and shut down before moving the VM or updating the host. Use a backup for recovery.

### How to report feedback

[Search existing issues](https://github.com/Spooky-Labs/spooktacular/issues) or [report a bug](https://github.com/Spooky-Labs/spooktacular/issues/new?template=bug.yml). Include the release, host and guest OS versions, session type, sanitized command, exit status, expected and actual results, and final VM state. Keep credentials, addresses, identifiers, raw logs and benchmark data private. [Report security issues privately](https://github.com/Spooky-Labs/spooktacular/security/advisories/new).

### Verify a CI-built download

Use a current [GitHub CLI](https://cli.github.com/manual/gh_attestation_verify). Download the artifact and `Spooktacular-0.11.0.sigstore.json` from the same release into an empty directory. Run this there. No GitHub login or token is required. The public tag lookup and initial trust data download need network access.

```sh
version=0.11.0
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

Follow the [Homebrew and package guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.11.0/Documentation/Reference/Homebrew.md) for the Spooky Labs tap. For a direct install, download the `.pkg` and its `.pkg.sha256` file into an empty directory. Run the following there and finish the installation in Installer.

```sh
shasum -a 256 -c Spooktacular-*.pkg.sha256 && open Spooktacular-*.pkg
```

On the first direct package install, run the setup command as the existing Mac user who will manage the VMs. Homebrew sets up the service automatically.

```sh
sudo /bin/bash /Applications/Spooktacular.app/Contents/Resources/service-control configure "$USER"
spook service status
man spook
```

[Quick start](https://github.com/Spooky-Labs/spooktacular/tree/v0.11.0#quick-start) · [Manual](https://github.com/Spooky-Labs/spooktacular/blob/v0.11.0/Installer/Resources/spook.1) · [Changes since v0.9.0](https://github.com/Spooky-Labs/spooktacular/compare/v0.9.0...v0.11.0)
