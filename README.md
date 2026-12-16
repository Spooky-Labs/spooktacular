![Spooktacular by Spooky Labs — macOS VMs on Apple Silicon](docs/assets/banner.svg)

[![Build on main](https://github.com/Spooky-Labs/spooktacular/actions/workflows/release.yml/badge.svg?branch=main&event=push)](https://github.com/Spooky-Labs/spooktacular/actions/workflows/release.yml?query=branch%3Amain+event%3Apush)
[![Documentation checks](https://github.com/Spooky-Labs/spooktacular/actions/workflows/docs.yml/badge.svg?branch=main)](https://github.com/Spooky-Labs/spooktacular/actions/workflows/docs.yml)
[![Documentation deployment](https://github.com/Spooky-Labs/spooktacular/actions/workflows/pages/pages-build-deployment/badge.svg)](https://github.com/Spooky-Labs/spooktacular/actions/workflows/pages/pages-build-deployment)
[![Homebrew tap](https://github.com/Spooky-Labs/homebrew-tap/actions/workflows/tap.yml/badge.svg?branch=main)](https://github.com/Spooky-Labs/homebrew-tap/actions/workflows/tap.yml)
[![Latest release](https://img.shields.io/github/v/release/Spooky-Labs/spooktacular?color=006b53&style=flat)](https://github.com/Spooky-Labs/spooktacular/releases/latest)
[![MIT license](https://img.shields.io/github/license/Spooky-Labs/spooktacular?color=006b53&style=flat)](LICENSE)

# Start a VM. Keep your shell.

**Spooktacular** runs macOS VMs in the background on your Mac with Apple Silicon. Start a guest with `spook run dev`, close Terminal or disconnect from the Mac, and come back later with `spook ssh dev`.

Run up to **two macOS guests** at once, each with its own NAT subnet and reserved IP address. Use `spook ps` to see what’s running.

[Download for Mac](https://github.com/Spooky-Labs/spooktacular/releases/latest) · [Try the terminal](https://spooky-labs.github.io/spooktacular/#demo) · [Quick start](#quick-start) · [Commands](#commands) · [How it works](#architecture) · [Get help](SUPPORT.md)

<a id="install"></a>

## 📦 Install

You’ll need **Apple Silicon, macOS 27 or later**, administrator access and room for the restore image and guest disks. Each macOS guest defaults to a 64 GiB virtual disk.

On a clean Mac, run Homebrew as the user who will manage the VMs.

```sh
brew install --cask spooky-labs/tap/spooktacular
spook service status
man spook
```

The [Spooky Labs tap](https://github.com/Spooky-Labs/homebrew-tap) installs the signed, notarized package and configures the background service under your account. For direct package installation, upgrades and removal, see the [installation guide](docs/homebrew.md).

> [!IMPORTANT]
> If you installed from a ZIP, keep that installation in place. The package cannot migrate it automatically.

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

Create a guest named `dev`. Spooktacular downloads a compatible macOS restore image from Apple and installs it. If you already have an image, use `spook create dev --ipsw /path/to/restore.ipsw` instead of the first command below.

```sh
spook create dev
spook run dev --wait
spook ps
```

On first boot, choose a password for the guest’s `developer` account. For an unattended first boot, pipe one line from a secret manager into `spook run dev --password-stdin --wait` in place of the interactive run command.

`--wait` waits for the guest’s SSH port to respond. Omit it to get your prompt back as soon as the VM starts. Verify the SSH host key when you first connect.

### Check in from any terminal on the Mac

`spook ps` lists active guests. In this example, `dev` and a second guest named `build` are running on different subnets. Your addresses may differ.

[![Example spook ps output showing build at 192.168.65.10 and dev at 192.168.64.10, each with four CPUs and 8 GiB of memory](docs/assets/terminal.svg)](https://spooky-labs.github.io/spooktacular/#demo)

Run a single command inside the guest or open an interactive shell.

```sh
spook exec dev -- sw_vers
spook ssh dev
```

Type `exit` to return to your Mac. The VM keeps running. When you’re finished, run `spook stop dev --ssh` on the Mac to shut down macOS through the guest’s `sudo` command.

> [!TIP]
> [Try the commands in your browser](https://spooky-labs.github.io/spooktacular/#demo). Pause `build`, run `spook ps`, then try `spook resume build`. The simulated terminal works without installing anything.

### Import a Linux guest

Linux guests can run alongside both macOS VMs, limited by host resources and available subnets.

Start with an installed ARM64 EFI raw disk with SSH enabled. Use the name of an existing user on the disk. The import copies the disk and preserves its size and accounts.

```sh
spook create worker --os linux --image ./worker.raw --user ubuntu
spook run worker --wait
spook exec worker -- uname -a
```

<a id="commands"></a>

## ⌨️ Command guide

| Task | Command |
| --- | --- |
| Check the host and service | `spook info` · `spook service status` |
| Cache a compatible Apple restore image | `spook image pull` |
| Set CPU, memory and disk size | `spook create build --cpus 4 --memory 8G --disk 64G` |
| List active guests or all machines | `spook ps` · `spook ps -a --json` |
| Start a guest and wait for SSH | `spook run dev --wait` |
| Open a shell or run one command | `spook ssh dev` · `spook exec dev -- hostname` |
| Inspect configuration and runtime state | `spook inspect dev` |
| Find subnets and reserved addresses | `spook network list` · `spook ip dev` |
| Pause and resume | `spook pause dev` · `spook resume dev` |
| Request shutdown or restart | `spook stop dev` · `spook restart dev --wait` |
| Remove a stopped guest and its disk | `spook rm dev` |

Run `spook --help` for all options. A guest may ignore a shutdown request. For macOS guests, `--ssh` requests shutdown from inside the guest. Reserve `--force` for emergencies because it cuts power and can lose data.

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

## 🎨 Terminal colors and manual

Run `man spook` after installation or `man ./docs/spook.1` from this checkout. The [manual](docs/spook.1) covers every command, unattended setup, SSH access, rollback and troubleshooting.

`spook ps -a` shows running guests in mint (`#59FFD7` on true-color terminals). Paused guests appear in yellow, transitions in cyan, stopped guests in gray and errors in red. The state is always written out.

Color defaults to `auto`. Use `spook --color never ps` or set `NO_COLOR=1` for plain text. Use `spook --color always ps` to send color through a pipe. JSON and `spook ip` stay plain in every mode.

## 🔑 Unattended setup

Create a VM and provide the first password through a pipe from a secret manager. In this example the password is already in the login Keychain.

```sh
spook create builder --user builder --full-name "CI Builder" --ssh-key ~/.ssh/id_ed25519.pub
security find-generic-password -s spook-builder -w | spook run builder --password-stdin --wait --timeout 1800 --setup bootstrap.sh
```

Passwords stay out of command arguments and the daemon's JSON records. Remote Login defaults to on and graphical auto-login defaults to off. Use `--auto-login` only on trusted guests. With `--no-remote-login`, SSH setup and waiting are unavailable. A headless machine without Remote Login needs another access method.

Repeat `--ssh-key FILE` to authorize multiple public keys. This step uses the host's OpenSSH and Expect tools after macOS provisions the first user. It trusts the first SSH host key for the VM's unique alias, so use it only on a trusted network. A changed host key fails verification. Have a matching private key available to OpenSSH or ssh-agent. After a timeout, use `spook wait builder --timeout 1800` to check TCP 22 and pipe the same password to `spook provision builder --password-stdin` to retry key installation.

Use `--setup FILE` on a run or restart for an explicit SSH command under the guest user. The CLI streams the script to /bin/sh -se and waits for its exit. A failure leaves the guest running. Retry a reviewed, idempotent script with `spook exec builder -- /bin/sh -se < bootstrap.sh`. A script runs only when requested. See [the roadmap](ROADMAP.md) for recurring guest launchd jobs and shared directories.

To add another standard account on a running Mac, pipe two lines to `spook account add builder --user tester --password-stdin`. The first line supplies the guest administrator password for sudo and the second supplies the new password. This requires a trusted SSH host key and working public-key login. Provisioning prompts currently assume English macOS. Verify account access inside the guest before relying on it in CI.

## 📸 Templates and snapshots

On an APFS storage volume, capture a stopped VM either before first boot for fresh accounts, or after shutdown for a prepared environment.

```sh
spook template create clean --from base
spook template list
spook create job --from clean --ephemeral
spook template rm clean --yes
```

Each child receives a private writable ASIF overlay and APFS clones of the frozen layers and platform files. Children can outlive their template. The stack limit is eight overlays. A prepared template inherits existing accounts and every secret on the disk, including SSH server keys. Sanitize it before sharing. Fresh first-boot templates are preferable for independent identities.

An ephemeral guest is removed with its snapshots on normal shutdown or explicit power-off. A failed guest may require manual cleanup. For a persistent VM, omit `--ephemeral`. Use a stopped, persistent VM for rollback.

```sh
spook snapshot create builder clean
spook snapshot list builder
spook snapshot restore builder clean --yes
spook snapshot rm builder clean --yes
```

Restore replaces the current disk, configuration and platform files. Snapshots exclude RAM and external data. Removing a VM deletes its snapshots.

## 🧰 Troubleshooting

<details>
<summary>What if the first boot times out?</summary>

Check `spook ps -a` and `spook inspect dev` from the host. The guest may still be starting. When SSH is ready, use `spook ssh dev`. The [support guide](SUPPORT.md) covers authentication, network checks and shutdown.

</details>

<details>
<summary>How do I use this from another computer?</summary>

Connect to the Mac over SSH as the operator you chose at installation. Run `spook ps` to find the guest, then `spook ssh dev`. Exit the guest shell to return to the host.

</details>

<details>
<summary>Can I use the output in scripts?</summary>

Use `spook ps -a --json` for all machines, `spook inspect dev` for one guest or `spook ip dev` for its reserved address.

</details>

## 🧪 Test

From the repository root, run `swift test` on macOS 27 with Xcode 27 selected. For the same run with coverage, use `bundle exec fastlane mac test`. SwiftPM writes coverage to `.build/debug/codecov/Spooktacular.json`. Open Package.swift in Xcode for individual Swift Testing cases. Keep using the Xcode project to sign and archive the two products.

The CLI suite checks arguments, output, requests and guest operations. The daemon suite sends requests and image file handles over anonymous XPC to the real service and manager in a private temporary directory. The tests use APFS and DiskImageKit, simulate the hypervisor and SSH prompts, and never start the installed launchd job, provision real accounts or download an IPSW. Use a signed Apple silicon host separately for live VM boot, vmnet and production code-signing acceptance tests.

## 🛠️ Build from source

On Apple Silicon, use Xcode 27, Ruby 3.3 and Bundler.

```sh
bundle install
bundle exec fastlane mac build
```

This builds both products and checks the CLI without distribution credentials. To run VMs, use a signed build with the virtualization and vmnet entitlements.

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

[Match](https://docs.fastlane.tools/actions/match/) defaults to read-only access to the private Spooky-Labs/spooktacular-certificates repository on master. For initial setup only, set FASTLANE_USER to the Apple Account Holder email, then run `bundle exec fastlane mac bootstrap_match` locally. Use the regular Apple login and two-factor prompts. Match stores the Developer ID Application signing identity and macOS profile for com.spooktacular.app encrypted in that repository. The verify_signing workflow input checks read-only retrieval separately from releasing. Set MATCH_PASSWORD and provide Git access. GitHub Actions uses MATCH_GIT_BASIC_AUTHORIZATION and a temporary signing keychain. Use SPOOK_SIGNING=xcode for automatic signing with an authorized Xcode account instead.

[Fastlane notarize](https://docs.fastlane.tools/actions/notarize/) requires either FL_NOTARIZE_KEYCHAIN_PROFILE naming a stored notarytool profile or APPLE_API_ISSUER_ID, APPLE_API_KEY_ID and APPLE_API_KEY_P8 (PEM or base64). An Xcode login alone cannot authenticate this action.

Rehearse the hosted release with workflow_dispatch on main. A plain vX.Y.Z tag builds and publishes on GitHub. For a locally signed package, set the version in Shared/Protocol.swift before building, push the reviewed source, then use `bundle exec fastlane mac stage` with authenticated GitHub CLI or GH_TOKEN. Protect main and version tag creation. Keep the signing and publication permissions separate.

</details>

## 🤝 Community

[Ask a question](https://github.com/Spooky-Labs/spooktacular/discussions/categories/q-a) · [Share a workflow](https://github.com/Spooky-Labs/spooktacular/discussions/categories/show-and-tell) · [Report a bug](https://github.com/Spooky-Labs/spooktacular/issues/new?template=bug.yml) · [Suggest a feature](https://github.com/Spooky-Labs/spooktacular/issues/new?template=feature.yml)

[Contributing](CONTRIBUTING.md) · [Accessibility](ACCESSIBILITY.md) · [Code of conduct](CODE_OF_CONDUCT.md) · [Report a vulnerability privately](SECURITY.md) · [Cite the project](CITATION.cff)

---

[MIT License](LICENSE) © 2026 [Spooky Labs Inc.](https://spookylabs.ai/)

Made with 🌲🌲🌲 in Cascadia
