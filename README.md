![Spooktacular by Spooky Labs — macOS VMs on Apple Silicon](docs/assets/banner.svg)

# Start a VM. Keep your shell.

> **Spooktacular** runs macOS virtual machines in the background on Apple Silicon. Start a development or CI machine with `spook run dev`, close Terminal, then reconnect later with `spook ssh dev`.

[![Latest release](https://img.shields.io/github/v/release/Spooky-Labs/spooktacular?color=006b53&style=flat)](https://github.com/Spooky-Labs/spooktacular/releases/latest)
[![Build on main](https://github.com/Spooky-Labs/spooktacular/actions/workflows/release.yml/badge.svg?branch=main&event=push)](https://github.com/Spooky-Labs/spooktacular/actions/workflows/release.yml?query=branch%3Amain+event%3Apush)
[![Documentation checks](https://github.com/Spooky-Labs/spooktacular/actions/workflows/docs.yml/badge.svg?branch=main)](https://github.com/Spooky-Labs/spooktacular/actions/workflows/docs.yml)
[![Documentation deployment](https://github.com/Spooky-Labs/spooktacular/actions/workflows/pages/pages-build-deployment/badge.svg)](https://github.com/Spooky-Labs/spooktacular/actions/workflows/pages/pages-build-deployment)
[![Homebrew tap](https://github.com/Spooky-Labs/homebrew-tap/actions/workflows/tap.yml/badge.svg?branch=main)](https://github.com/Spooky-Labs/homebrew-tap/actions/workflows/tap.yml)
[![MIT license](https://img.shields.io/github/license/Spooky-Labs/spooktacular?color=006b53&style=flat)](LICENSE)

[Install](#install) · [Run your first VM](#quick-start) · [Try the browser demo](https://spooky-labs.github.io/spooktacular/#demo) · [Commands](#commands) · [Get help](#support) · [Contribute](#contribute)

- Run **up to two macOS guests** at once, each with a reserved IP address and its own NAT subnet. Linux guests can run alongside them.
- Install [guest environments](Environments/README.md) for GitHub Actions, GitLab Runner or OpenClaw. Attach independent ASIF data disks and share read-only installers.
- Automate first boot with a guest account, SSH keys and a setup script.
- Create disposable VMs from a template or roll a stopped VM back to a snapshot.

<a id="install"></a>

## 📦 Install

You need a Mac with **Apple Silicon and macOS 27 or later**, administrator access for installation, and space for the restore image and guest disks. Each new macOS VM defaults to a 64 GiB virtual disk.

> [!IMPORTANT]
> Already installed from a ZIP? Keep that installation in place. The package cannot migrate it automatically. Read the [upgrade guide](docs/homebrew.md) before changing installation methods.

On a clean Mac, run Homebrew as the user who will manage the VMs.

```sh
brew install --cask spooky-labs/tap/spooktacular
spook service status
```

Check that the service reports `online` for `spookd` and that both Virtualization and vmnet show `entitled`. The [Spooky Labs tap](https://github.com/Spooky-Labs/homebrew-tap) installs the signed, notarized package and configures the service for your account.

Prefer Apple's Installer? [Download the package and checksum](https://github.com/Spooky-Labs/spooktacular/releases/latest) and follow the [direct installation steps](docs/homebrew.md#install-the-package-directly) to register your account.

<details>
<summary>Install from the standalone ZIP on a clean Mac</summary>

1. Download the notarized ZIP and matching `.zip.sha256` file from [GitHub Releases](https://github.com/Spooky-Labs/spooktacular/releases/latest) into an empty folder.
2. Open Terminal in that folder. Verify the checksum and extract the package.

   ```sh
   shasum -a 256 -c Spooktacular-*.zip.sha256 && ditto -x -k Spooktacular-*.zip .
   ```

3. After verification succeeds, run the installer as the Mac user who will manage the guests.

   ```sh
   cd Spooktacular
   sudo ./install.sh "$PWD" "$USER"
   spook info
   spook service status
   ```

The installer registers a system LaunchDaemon that runs under your non-root account. To use a separate existing service account, append that username to the install command. The ZIP installer supports first installations only.

</details>

<a id="quick-start"></a>

## 🚀 Run your first macOS VM

**1. Create the guest on your Mac.** This downloads a compatible macOS restore image from Apple and installs macOS. If you already have an image, use `spook create dev --ipsw /path/to/restore.ipsw`.

```sh
spook create dev
```

**2. Start the VM.** On first boot, choose a password for the guest’s `developer` account. The prompt hides what you type.

```sh
spook run dev --wait
spook ps
```

`--wait` waits for an SSH greeting from the guest. Omit it to get your prompt back as soon as the VM starts. Look for `dev` in the list of running VMs. This example also shows a second guest named `build`.

[![spook ps lists build and dev as running on separate subnets, each with four CPUs and 8 GiB of memory.](docs/assets/terminal.svg)](https://spooky-labs.github.io/spooktacular/#demo)

**3. Connect from any terminal on the host.** Verify the guest’s SSH host key on your first connection. For unattended access, [provision an SSH key](#workflows) before running commands in CI. Run one command to check the guest’s macOS version, then open a shell.

```sh
spook exec dev -- sw_vers
spook ssh dev
```

**4. Leave the guest running or shut it down.** Type `exit` to return to your Mac. You can reconnect later with `spook ssh dev`. To shut down macOS now, run this on the host and enter the guest’s sudo password if prompted.

```sh
spook stop dev --ssh
```

<a id="commands"></a>

## ⌨️ Everyday commands

| On the host Mac | What it does |
| --- | --- |
| `spook info` | Check the host and background service |
| `spook ps` | List active guests |
| `spook ps -a --json` | List all guests, including stopped ones, as JSON |
| `spook inspect dev` | Show configuration and runtime state |
| `spook network list` | Show reserved subnets |
| `spook ip dev` | Print just the guest’s IP address |
| `spook pause dev` | Suspend execution while keeping the VM in memory |
| `spook resume dev` | Continue a paused guest |
| `spook stop dev` | Ask the guest to shut down through Apple’s Virtualization framework |
| `spook rm dev` | Permanently delete a stopped VM, its disk and its snapshots after confirmation |

Run `spook --help` for a summary or `man spook` for the [full command reference](docs/spook.1). See [VM workflows](#workflows) for examples and [how it works](#architecture) for networking details.

Status labels always include text. Use `spook --color never ps` or set `NO_COLOR=1` to disable color. JSON and `spook ip` always stay plain.

<a id="workflows"></a>

## 🛠️ VM workflows

<details>
<summary>Choose CPU, memory and disk size</summary>

Cache the latest compatible restore image and create a guest with four virtual CPUs, 8 GiB of memory and a 64 GiB disk. The restore image determines the minimum CPU and memory requirements.

```sh
spook image pull
spook create build --cpus 4 --memory 8G --disk 64G
```

</details>

<details>
<summary>Automate first boot with SSH keys and a setup script</summary>

This example assumes you have a Keychain password named `spook-builder`, a matching SSH key pair and a reviewed local `bootstrap.sh`. Run it on a trusted network. Key provisioning accepts the first SSH host key for this VM and rejects a changed key.

```sh
spook create builder --user builder --full-name "CI Builder" \
  --ssh-key ~/.ssh/id_ed25519.pub
security find-generic-password -s spook-builder -w | \
  spook run builder --password-stdin --timeout 1800 --setup bootstrap.sh
```

`--password-stdin` reads one line on first boot. The password stays out of command arguments and the daemon’s JSON records. Repeat `--ssh-key` to authorize more keys. Keep Remote Login enabled and make the matching private key available to OpenSSH.

`--setup` waits for SSH and runs the script as the guest user with `/bin/sh -se`. It runs only when requested. A failed script leaves the VM running. If key installation timed out, check `spook wait builder --timeout 1800` and pipe the same password to `spook provision builder --password-stdin`.

To add a standard account, pipe two lines to `spook account add builder --user tester --password-stdin`. Supply the guest administrator’s password first and the new password second. This requires a trusted host key and working public-key login.

For an existing guest without a saved public key, run `spook provision builder --ssh-key ~/.ssh/id_ed25519.pub` on a trusted network. Supply the current guest password interactively or use `--password-stdin`. OpenSSH uses `SSH_ASKPASS` to receive the password over a private pipe. For headless builds, leave graphical auto-login off. Setup Assistant can still appear on the guest console even when SSH works.

</details>

<details>
<summary>Create disposable guests from a template</summary>

Use APFS storage and a stopped source VM. For independent accounts, capture the template before first boot. A template made after setup copies accounts, SSH host keys and other secrets on disk.

```sh
spook create base
spook template create clean --from base
spook template list
spook create job --from clean --ephemeral
```

Each child has its own writable disk layer and can outlive its template. An ephemeral VM and its snapshots are deleted after normal shutdown or explicit power-off. A failed guest may need manual cleanup. Omit `--ephemeral` to keep the VM.

</details>

<details>
<summary>Save and restore a snapshot</summary>

Stop the persistent guest first. On APFS, save its disk, configuration and platform files before making changes.

```sh
spook snapshot create dev before-update
spook snapshot list dev
```

To roll back, stop the guest again. **Restoring replaces the current disk and configuration.** Snapshots exclude memory and external data.

```sh
spook snapshot restore dev before-update --yes
```

</details>

<details>
<summary>Import a Linux guest</summary>

Start with an installed ARM64 EFI raw disk with SSH enabled. Replace `ubuntu` with an existing user on the disk. Importing copies the disk and preserves its size and accounts. Host resources and available subnets limit how many Linux guests can run.

```sh
spook create worker --os linux --image ./worker.raw --user ubuntu
spook run worker --wait
spook exec worker -- uname -a
```

</details>

<a id="architecture"></a>

## 🧭 How it works

```mermaid
flowchart LR
    cli["spook CLI"] -->|Local XPC| daemon["spookd · LaunchDaemon"]
    daemon -->|Virtualization.framework| vm1["macOS guest · subnet A"]
    daemon -->|Virtualization.framework| vm2["macOS or Linux · subnet B"]
    cli -.->|OpenSSH| vm1
    cli -.->|OpenSSH| vm2
```

The CLI talks to `spookd` over local XPC. Both processes check each other’s code signatures. The daemon checks the operator’s user ID and keeps the VMs running through Apple’s Virtualization framework.

For remote access, SSH to the Mac first, then run `spook ssh dev` or `spook exec dev -- hostname` there. The CLI uses OpenSSH to connect to the guest.

[Explore the network demo](https://spooky-labs.github.io/spooktacular/#network) to follow a hostname request from the Mac to either guest and back.

> [!IMPORTANT]
> Each guest gets a separate NAT subnet through vmnet. Host routing can still allow traffic between networks. Check local routes, VPNs and firewall rules before running untrusted guests.

<a id="support"></a>

## 🧰 Support and known limits

Spooky Labs maintains Spooktacular. For community help, check the [troubleshooting guide](SUPPORT.md) or [ask in Discussions](https://github.com/Spooky-Labs/spooktacular/discussions/categories/q-a).

- **First boot timed out?** Check `spook ps -a` and `spook inspect dev`. The guest may still be starting. Use `spook wait dev` to check again. A reachable SSH port doesn’t guarantee authentication.
- **A third macOS VM won’t start?** Paused macOS guests count toward the two-guest limit. Resume and shut down one of them to free a slot.
- **Shutdown timed out?** A guest can ignore the native request. Try `spook stop dev --ssh` on a running Mac guest with Remote Login enabled. Forced power-off can lose data.

[Report a bug](https://github.com/Spooky-Labs/spooktacular/issues/new?template=bug.yml) · [Suggest a feature](https://github.com/Spooky-Labs/spooktacular/issues/new?template=feature.yml) · [Report a vulnerability privately](SECURITY.md)

## Live monitoring and automation

In 0.3.0, `spook ps` still prints one snapshot by default. Use `--watch` to follow changes or `spook top` for an interactive view.

```sh
spook top                             # Select a VM with the arrow keys
spook ps -a --watch --interval 1       # Refresh the inventory every second
spook stats --guest --json            # Read guest counters over trusted SSH
spook events --since 15m --json       # Stream lifecycle changes to a script
spook doctor                          # Check the host and service
```

Use `spook create --interactive` for guided setup or save defaults with `spook config set profiles.ci.memory 8G`. Try `spook create builder --profile ci --dry-run` to preview the request.

See the [command reference](docs/commands.md) and [manual](docs/spook.1) for file transfers, batch execution, storage, shell completion and exit codes.

## 📋 Changelog

[v0.4.0](https://github.com/Spooky-Labs/spooktacular/releases/tag/v0.4.0) adds composable guest recipes, OCI signing and verification, ASIF boot disks, volume management and read-only directory sharing.

[v0.3.0](https://github.com/Spooky-Labs/spooktacular/releases/tag/v0.3.0) adds live monitoring, SSH key provisioning for existing guests, shell completions and [DocC guides](Documentation/README.md).

[v0.2.0](https://github.com/Spooky-Labs/spooktacular/releases/tag/v0.2.0) added the Homebrew installer, unattended provisioning, templates, snapshots, terminal colors and `man spook`. See [all release notes](https://github.com/Spooky-Labs/spooktacular/releases) for the full history or [the roadmap](ROADMAP.md) for planned work.

<a id="contribute"></a>

## 🤝 Contribute

- **Documentation and design** — [Report a confusing step](https://github.com/Spooky-Labs/spooktacular/issues/new?template=documentation.md) or [an accessibility barrier](https://github.com/Spooky-Labs/spooktacular/issues/new?template=accessibility.yml). Include the page or command, what you expected and what happened. Remove private details from screenshots.
- **Website** — Open [`docs/index.html`](docs/index.html) locally. Reuse the [design tokens](docs/design/tokens.css) and [components](docs/design/components.css). Check narrow screens, keyboard navigation and reduced motion.
- **Swift** — Follow the [contributing guide](CONTRIBUTING.md) to build both products. Use `swift test` for CLI and XPC changes. Describe any live VM checks separately in your pull request.

<details>
<summary>Build and test from source</summary>

On Apple Silicon with macOS 27 or later, use Xcode 27, Ruby 3.3 and Bundler. Run these commands from the repository root.

```sh
bundle install
bundle exec fastlane mac build
bundle exec fastlane mac test
```

The unsigned build checks both products. Swift Testing runs through SwiftPM with coverage in `.build/debug/codecov/Spooktacular.json`. Open `Package.swift` in Xcode to run individual tests. The suites exercise the CLI and anonymous XPC in temporary storage with simulated hypervisor and SSH behavior. Booting real guests requires a signed daemon with virtualization and vmnet entitlements.

</details>

<details>
<summary>Signing, notarization and GitHub Releases</summary>

| Fastlane lane | Purpose |
| --- | --- |
| `mac test` | Run Swift Testing with code coverage. |
| `mac bootstrap_match` | Initialize signing locally as the Apple Account Holder. |
| `mac bootstrap_installer` | Add the Developer ID Installer identity to encrypted Match storage as the Account Holder. |
| `mac signing` | Read the Developer ID Application certificate, key and profile from private encrypted Match storage. |
| `mac verify_signing` | Export both products with Match and validate Developer ID signatures and entitlements without notarizing or publishing. |
| `mac release` | Build, export, verify, notarize, staple and package locally under build/release. |
| `mac verify` | Check the ZIP, optional signed package, checksums, Developer ID team and identifiers, entitlements, version, ticket and Gatekeeper assessment. |
| `mac stage` | Stage the verified release assets on GitHub and push one annotated version tag from a clean, reviewed main branch. |
| `mac publish_staged` | Have Actions verify the draft against the commit and tag digest before publishing. |

Routine releases use read-only [Fastlane Match](https://docs.fastlane.tools/actions/match/) and [Fastlane notarize](https://docs.fastlane.tools/actions/notarize/). Reserve the bootstrap lanes for initial certificate provisioning by the Apple Account Holder. See the [maintainer checklist](docs/homebrew.md#maintainer-checklist) for signing, package verification and tap updates.

For a local release, set `SPOOK_PACKAGE=1` and provide either `FL_NOTARIZE_KEYCHAIN_PROFILE` or the Actions secrets `APPLE_API_ISSUER_ID`, `APPLE_API_KEY_ID` and `APPLE_API_KEY_P8` through the environment. Keep credentials out of pull requests.

Rehearse on `main` with the [release workflow](https://github.com/Spooky-Labs/spooktacular/actions/workflows/release.yml). Pushing a plain `vX.Y.Z` tag builds and publishes on GitHub. To publish previously verified artifacts, use `bundle exec fastlane mac stage` from a clean, pushed `main` with the matching version in `Sources/Shared/Protocol.swift`.

</details>

[Code of conduct](CODE_OF_CONDUCT.md) · [Accessibility](ACCESSIBILITY.md) · [Contributors](https://github.com/Spooky-Labs/spooktacular/graphs/contributors) · [Share a workflow](https://github.com/Spooky-Labs/spooktacular/discussions/categories/show-and-tell) · [Cite Spooktacular](CITATION.cff)

## 📄 License

Spooktacular is available under the [MIT License](LICENSE). Copyright © 2026 [Spooky Labs Inc.](https://spookylabs.ai/)

---

Made with 🌲🌲🌲 in Cascadia
