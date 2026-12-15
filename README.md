![Spooktacular by Spooky Labs — macOS and Linux VMs for Apple silicon](docs/assets/banner.png)

[![Build on main](https://github.com/Spooky-Labs/spooktacular/actions/workflows/release.yml/badge.svg?branch=main&event=push)](https://github.com/Spooky-Labs/spooktacular/actions/workflows/release.yml?query=branch%3Amain+event%3Apush)
[![Documentation deployment](https://github.com/Spooky-Labs/spooktacular/actions/workflows/pages/pages-build-deployment/badge.svg)](https://github.com/Spooky-Labs/spooktacular/actions/workflows/pages/pages-build-deployment)
[![Latest release](https://img.shields.io/github/v/release/Spooky-Labs/spooktacular?color=6e52ff)](https://github.com/Spooky-Labs/spooktacular/releases/latest)
[![MIT license](https://img.shields.io/github/license/Spooky-Labs/spooktacular?color=007c70)](LICENSE)

**Spooktacular** runs macOS and Linux virtual machines from your Mac’s terminal. Start a VM with `spook run dev`, close your shell, and come back later with `spook ssh dev`. One local daemon keeps the guests running.

[Download for Mac](https://github.com/Spooky-Labs/spooktacular/releases/latest) · [Command guide](#commands) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md)

![Example spook ps session showing dev and build running on separate NAT subnets](docs/assets/terminal.svg)

## 📦 Install

You need an **Apple silicon Mac running macOS 27 or later**, an administrator account for installation, and space for a restore image and guest disks. Each new macOS VM defaults to a 64 GiB virtual disk.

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

The installer handles first installations only. It registers a system LaunchDaemon that runs under your non-root account. To run it under a separate existing service account, append that username to the install command.

## 🚀 Run your first macOS VM

```sh
spook create dev
spook run dev --wait
spook exec dev -- sw_vers
```

`create` downloads a compatible macOS restore image from Apple and installs the guest. To use a local image, run `spook create dev --ipsw /path/to/restore.ipsw` instead. On first boot, choose a password for the guest’s `developer` account. Verify the SSH host key when you connect.

Omit `--wait` to get your prompt back after startup. With the flag, the CLI waits for TCP port 22 to respond. Authentication happens when you run `ssh` or `exec`.

```sh
spook ssh dev
# Run exit inside the guest to return to your Mac.
spook stop dev --ssh
```

Up to **two macOS guests** can be active on a host. Linux guests can run alongside them as host resources and available networks permit.

### Import a Linux guest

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
| Inspect configuration and runtime state | `spook inspect dev` |
| Find subnets and reserved addresses | `spook network list` · `spook ip dev` |
| Pause and resume | `spook pause dev` · `spook resume dev` |
| Request shutdown or restart | `spook stop dev` · `spook restart dev --wait` |
| Remove a stopped guest and its disk | `spook rm dev` |

Run `spook --help` for all options. A guest may ignore a shutdown request. Use `--ssh` for shutdown through the guest OS with sudo. Reserve `--force` for emergencies because it cuts power and can lose data.

## 🧭 How it works

```mermaid
flowchart LR
    cli["spook CLI"] -->|Local XPC| daemon["spookd · LaunchDaemon"]
    daemon -->|Virtualization.framework| vm1["macOS guest · subnet A"]
    daemon -->|Virtualization.framework| vm2["macOS or Linux · subnet B"]
    cli -.->|OpenSSH| vm1
    cli -.->|OpenSSH| vm2
```

The CLI and daemon check each other’s code signatures. The daemon checks the operator’s user ID and manages VM lifetimes. The CLI uses OpenSSH for guest sessions and commands. To work remotely, SSH to the Mac first and run `spook` there.

> [!IMPORTANT]
> Each guest gets a separate NAT subnet through vmnet. Host routing can still allow traffic between networks. Check local routes, VPNs and firewall rules before running untrusted guests.

## Build and release

Use Xcode 27 on Apple silicon, Ruby 3.3 and Bundler. Run `bundle install` and `bundle exec fastlane mac build` to build the CLI and archive the daemon without distribution credentials.

For local signing, set the version in `Shared/Protocol.swift`, commit and push the reviewed code, then run `bundle exec fastlane mac release`. Check the ZIP, then run `bash fastlane/stage.sh` with GitHub CLI authenticated. This stages the two assets and pushes an annotated tag containing the ZIP digest. Actions checks the digest, installer, signatures, app version and notarization ticket before publishing the draft.

For hosted signing, push a version tag such as `v0.1.0` on a reviewed commit to publish a GitHub release automatically. The workflow checks the tag format, sets the CLI and app versions, exports both binaries with Developer ID signing, verifies their identities and the daemon's entitlements, then notarizes and staples the app. GitHub publishes the ZIP and checksum only after validation succeeds.

The signing job needs the team App Store Connect API credentials in `APPLE_API_KEY_ID`, `APPLE_API_ISSUER_ID` and `APPLE_API_KEY_P8` (PEM or base64). The key must be authorized for cloud-managed Developer ID signing, provisioning and notarization. Restrict version tag creation to trusted maintainers.

Run the Spooktacular workflow manually on main to rehearse signing and notarization. A manual run saves a short-lived artifact and does not publish a release.

With an authorized account signed in to Xcode, run `bundle exec fastlane mac release` locally to submit to Apple and create a verified ZIP in `build/release`. The local lane does not publish to GitHub.

## 🤝 Community

[Report a bug](https://github.com/Spooky-Labs/spooktacular/issues/new/choose) · [Contribute](CONTRIBUTING.md) · [Accessibility](ACCESSIBILITY.md) · [Code of conduct](CODE_OF_CONDUCT.md) · [Report a vulnerability privately](SECURITY.md)

[MIT License](LICENSE) © 2026 Spooky Labs Inc.
