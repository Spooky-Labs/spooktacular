![Spooktacular — macOS VMs on Apple Silicon. spookylabs$ spook run dev starts a VM on the Mac mini host.](docs/assets/banner.svg)

# Spooktacular

Run macOS VMs on Apple Silicon from your shell. Start a CI runner in a VM on an EC2 Mac, close your laptop, then reconnect with `spook ssh build`. The host keeps the VM running.

[![Latest release](https://img.shields.io/github/v/release/Spooky-Labs/spooktacular?color=006b53)](https://github.com/Spooky-Labs/spooktacular/releases/latest)
[![Build and Swift tests](https://github.com/Spooky-Labs/spooktacular/actions/workflows/release.yml/badge.svg?branch=main&event=push)](https://github.com/Spooky-Labs/spooktacular/actions/workflows/release.yml?query=branch%3Amain+event%3Apush)
[![Documentation checks](https://github.com/Spooky-Labs/spooktacular/actions/workflows/docs.yml/badge.svg?branch=main)](https://github.com/Spooky-Labs/spooktacular/actions/workflows/docs.yml)
[![MIT license](https://img.shields.io/github/license/Spooky-Labs/spooktacular?color=006b53)](LICENSE)

[Install](#install) · [Quick start](#quick-start) · [Documentation](https://spooktacular.io/docs/) · [Command reference](https://spooktacular.io/docs/documentation/spooktacular/commands/) · [Try the CLI in your browser](https://spooktacular.io/features/#demo)

One Mac can run two macOS guests at once. Keep `dev` on the Xcode version your team ships with. Give `build` a clean copy of macOS for each CI job, or use it to try the next SDK. You can run Linux guests alongside them.

[![Example of spookylabs$ spook ps showing two running macOS guests, build and dev, on separate subnets. Try the simulated terminal in your browser.](docs/assets/terminal.svg)](https://spooktacular.io/features/#demo)

<a id="install"></a>

## 📦 Install

[![Homebrew checks](https://github.com/Spooky-Labs/homebrew-tap/actions/workflows/tap.yml/badge.svg?branch=main)](https://github.com/Spooky-Labs/homebrew-tap/actions/workflows/tap.yml)

Use an **Apple Silicon Mac running macOS 27 or later**. You need administrator access to install the service and space for Apple's restore image, the installed OS and future writes. New macOS disks grow as you write to them, with a default capacity of 64 GiB.

Run Homebrew as the user who will manage the VMs. On EC2 Mac, SSH into the host first. No graphical login is required.

```sh
brew install --cask spooky-labs/tap/spooktacular
spook service status
spook doctor
```

The [Spooky Labs tap](https://github.com/Spooky-Labs/homebrew-tap) installs the signed, notarized package and sets up the background service for your current Mac user. No signup is required. Look for `spookd` online with both Virtualization and vmnet entitled. Resolve any failed checks before creating a VM.

**On EC2 Mac**, [test HTTPS inside the guest](docs/ec2-retest.md#ec2-networking) before installing runners. The host MTU shown by `spook doctor` alone cannot establish whether guest downloads work.

[Verify a download without a GitHub login](SECURITY.md#verify-a-download) · [Install the package directly](docs/homebrew.md#install-the-package-directly) · [Upgrade or uninstall](docs/homebrew.md) · [Retry a Homebrew 7 install](docs/homebrew.md#retry-an-interrupted-installation)

> [!IMPORTANT]
> Already using the standalone ZIP? Keep it in place. The package installer cannot migrate a ZIP installation. Back up stopped guests before changing installation methods.

<details>
<summary>Install the standalone ZIP on a clean Mac</summary>

Download the ZIP and its matching `.zip.sha256` file from [Releases](https://github.com/Spooky-Labs/spooktacular/releases/latest) into an empty directory. In that directory, verify and extract the archive.

```sh
shasum -a 256 -c Spooktacular-*.zip.sha256 && ditto -x -k Spooktacular-*.zip .
```

After verification succeeds, run the installer. The ZIP installer supports first installations only.

```sh
cd Spooktacular
sudo ./install.sh "$PWD" "$USER"
spook doctor
```

</details>

<a id="quick-start"></a>

## 🚀 Run your first macOS VM

**1. Install macOS.** On the host, choose an unused name such as `dev`. `spook create` downloads a compatible restore image from Apple if needed, installs macOS and leaves the VM stopped. Allow time for the download and installation.

```sh
spook create dev
```

**2. Boot and sign in.** On a trusted network, supply an existing public key on first boot. The matching private key must be available to OpenSSH on the Mac. Set a password for the guest’s `developer` account when prompted. Provisioning accepts the first SSH server key for this VM and rejects later changes.

```sh
spook run dev --ssh-key ~/.ssh/id_ed25519.pub --wait
spook ssh dev
```

**No key pair yet?** For interactive use, omit `--ssh-key ~/.ssh/id_ed25519.pub` and verify the fingerprint on first login. Before scripting an existing password-only Mac, run `spook provision dev --ssh-key ~/.ssh/id_ed25519.pub` with your public key. The `--wait` flag checks the SSH greeting only.

Inside the VM, run `sw_vers` to check the macOS version. Type `exit` to return to the host. The VM keeps running after you disconnect.

**3. Check in from another terminal on the host.** List active VMs and run a command inside `dev` without opening a shell.

```sh
spook ps
spook exec dev -- sw_vers
```

Arguments after `--` are literal. For a trusted shell script, use `spook exec dev --shell 'sw_vers && id'`.

**4. Shut down when you're done.** Request a native shutdown, then check for `stopped`. Your disk stays available for the next `spook run dev`.

```sh
spook stop dev
spook ps -a
```

macOS can wait for confirmation. If the request times out after 120 seconds and the guest is still running, `spook stop dev --ssh` asks macOS to shut down from inside the VM. It can prompt for the guest’s administrator password. For unattended shutdown, use the [CI example](#workflows). A timeout never forces power off. [Shutdown guide](https://spooktacular.io/docs/documentation/spooktacular/lifecycle/)

<a id="environments"></a>

## 🧩 Give each VM a job

[![OCI recipes](https://img.shields.io/badge/GHCR-signed_recipes-006b53)](https://github.com/Spooky-Labs/spooktacular/pkgs/container/spooktacular)

An **environment** is a JSON recipe with installation steps and checks. Spooktacular runs them over SSH inside the guest. You supply the OS and connect the software to your account after installation. Each VM can use a different recipe.

| Download a v0.5.0 recipe | Guest | Next step |
| --- | --- | --- |
| [GitHub Actions Runner](https://github.com/Spooky-Labs/spooktacular/releases/download/v0.5.0/github-runner.json) | macOS 27 | Register the self-hosted runner with GitHub. |
| [GitLab Runner](https://github.com/Spooky-Labs/spooktacular/releases/download/v0.5.0/gitlab-runner.json) | macOS 27 | Register the runner and configure its user session. |
| [OpenClaw](https://github.com/Spooky-Labs/spooktacular/releases/download/v0.5.0/openclaw.json) | ARM64 Linux | Onboard the gateway with your own credentials. |

### Set up a GitHub Actions runner

Download `github-runner.json` above and the [matching checksums](https://github.com/Spooky-Labs/spooktacular/releases/download/v0.5.0/environments.sha256) into the same directory. Verify the file and review the commands before running them.

```sh
grep '  github-runner.json$' environments.sha256 | shasum -a 256 -c -
spook environment inspect github-runner.json
```

On a trusted host-to-guest network, use an existing SSH public key whose private key is available to OpenSSH on the host. Provisioning accepts the first SSH host key for this VM and rejects later changes.

```sh
spook environment run github-runner.json --name build --ssh-key ~/.ssh/id_ed25519.pub
```

This creates and boots `build`, prompts for the initial guest password, installs the runner and runs the recipe checks. Connect with `spook ssh build`, then [register the runner](Environments/README.md) from `~/actions-runner`. Install any build tools your jobs need, such as Xcode.

<details>
<summary>Reuse a recipe, customize one or publish it to a registry</summary>

- **Existing VM.** With trusted key-based SSH access to a running guest, use `spook environment apply build my-tools.json`. Review the steps first. A failed installation leaves the VM running for diagnosis.
- **Community examples.** Browse the [Recipe Showcase](https://github.com/Spooky-Labs/spooktacular/discussions/65). Review community scripts and inherited recipes before running them.
- **Editor support.** [Set up recipe validation](Environments/README.md#validate-in-an-editor) with the [v1 JSON Schema](https://spooktacular.io/schemas/environment-v1.schema.json). See the [agent documentation index](https://spooktacular.io/llms.txt) for release-specific references.
- **Custom setup.** Use `from` to inherit a local recipe. Run `spook environment build my-tools.json --output portable.json` to combine the files. Parent installation steps run first, followed by child steps and then all checks.
- **Signed OCI recipes.** Install ORAS and Cosign with `brew install oras cosign`. Use `spook environment push` to publish and `spook environment pull` to verify and download. The [public GHCR package](https://github.com/Spooky-Labs/spooktacular/pkgs/container/spooktacular) supports anonymous downloads. Follow the [signed pull example](Environments/README.md#signed-oci-artifacts) for your installed CLI version.

See the [environment guide](Environments/README.md) for working examples, Linux image requirements and signature verification.

</details>

<a id="commands"></a>

## ⌨️ Everyday commands

`spook ps` shows one snapshot. For a live dashboard, run **`spook top`** in a terminal. Select a VM with the arrow keys, press Return to open SSH or press Q to quit.

| Task | Command |
| --- | --- |
| Watch all guests, including stopped VMs | `spook ps -a --watch` |
| Export the inventory for a script | `spook ps -a --json` |
| Check a guest’s configuration and last error | `spook inspect dev` |
| See reserved addresses and subnets | `spook network list` |
| Pause a VM, then resume it | `spook pause dev` · `spook resume dev` |
| Follow lifecycle events for one VM | `spook logs dev --since 10m --follow` |
| Sample up to two running guests at a time over SSH | `spook stats --guest` |
| Copy a local directory into a running guest | `spook cp ./src dev:src` |
| Check disk usage on the host | `spook system df` |

Guest metrics and file transfers need trusted, noninteractive SSH access. Use `spook --help` for a command list or `man spook` for examples and exit codes. [Full command reference](docs/commands.md) · [Manual](docs/spook.1)

<a id="workflows"></a>

## 🛠️ Repeatable workflows

<details>
<summary><strong>Start an unattended macOS guest from CI</strong></summary>

Use an existing SSH key pair on the host. The guest’s first SSH host key is accepted automatically, so use a trusted network. This example reads the initial guest password from a macOS Keychain entry named `spook-ci` that the session can access without a prompt. Substitute your secret provider as needed.

```sh
spook create ci --ssh-key ~/.ssh/id_ed25519.pub
security find-generic-password -s spook-ci -w | spook run ci --password-stdin --wait
spook exec ci -- sw_vers
security find-generic-password -s spook-ci -w | spook stop ci --ssh --password-stdin
```

`--wait` checks for an SSH greeting. `spook exec` confirms authenticated access. The last command supplies the guest administrator password to sudo over verified SSH. Use `spook restart ci --ssh --password-stdin --wait` with the same pipe to restart a running VM. For a password-only guest, use [the provisioning guide](https://spooktacular.io/docs/documentation/spooktacular/guestaccess/) to add a key. Keep secrets out of arguments, recipes and templates.

</details>

<details>
<summary><strong>Make a disposable VM for each build</strong></summary>

Capture a template **before the first boot** so each child can create its own account and SSH host keys. A template taken after provisioning can copy credentials and server keys.

```sh
spook create base
spook template create clean --from base
spook create job --from clean --ephemeral --ssh-key ~/.ssh/id_ed25519.pub
spook run job --wait
```

Each child gets a new machine identity, network reservation and writable disk overlay. Stopping `job` deletes that VM. Copy out any results you need first. The template remains available for the next job.

**Already provisioned a template?** On a trusted network with trusted sibling VMs, boot a new clone, then run `spook provision job --rotate-host-keys` before the first login under its new alias. This requires a trusted source host key, an inherited SSH login key and the guest administrator password. Rotation leaves all other copied credentials in place. [Prepared clone instructions](https://spooktacular.io/docs/documentation/spooktacular/guestaccess/)

</details>

<details>
<summary><strong>Save a checkpoint or keep data across rebuilds</strong></summary>

For a **stopped** guest, capture a rollback point before trying a change. New macOS boot disks use Apple Sparse Image Format (ASIF). Existing RAW disks still work.

```sh
spook snapshot create dev baseline
spook disk inspect dev --json
```

[Restoring a snapshot](https://spooktacular.io/docs/documentation/spooktacular/storage/) replaces the VM’s current disk and configuration. For data that should survive a rollback or VM deletion, attach a separate volume. The example also shares an existing `$HOME/Installers` directory read-only. Include only files the guest may read. Sharing requires the operator and service account to match.

```sh
spook volume create workspace --size 16G
spook run dev --volume workspace --share "$HOME/Installers"
```

Identify and format the new blank disk inside the guest. Supply the attachment flags on each boot and back up the volume separately.

</details>

<details>
<summary><strong>Run Linux alongside macOS</strong></summary>

Use a bootable ARM64 EFI raw disk with SSH configured. Select an existing account on the disk and verify the host fingerprint on first connection.

```sh
spook create worker --os linux --image ./worker.raw --user ubuntu
spook run worker --wait
spook ssh worker
```

</details>

<a id="storage"></a>

## 💾 One disk per VM

Keep `dev` running while you restore `build`. On an EC2 Mac, attach two EBS volumes to the **host**. [Prepare both as APFS volumes](docs/ec2-storage.md) and check the mount points before creating either guest.

<p align="center">
  <img src="docs/assets/guest-storage.svg" width="440" alt="Two macOS guests with separate boot disks. SpookA stays online while the operator replaces SpookB." />
</p>

For two new VMs with unused names, run these commands on the host with v0.5.0 or later.

```sh
spook create dev --storage /Volumes/SpookA
spook create build --storage /Volumes/SpookB
```

Each volume holds that guest’s boot disk, Mac identity and snapshots. Stop the guest and use `spook storage detach build --yes` to keep its files when moving it. `spook rm` deletes them.

[Recover one guest](https://spooktacular.io/docs/documentation/spooktacular/independentstorage/) · [Move an existing VM and verify the restore](docs/ec2-storage.md)

<a id="architecture"></a>

## 🧭 How it works

On each host, `spook` sends local XPC requests to `spookd`, a non-root service managed by launchd. The two processes verify each other’s code signatures. The service checks the operator’s user ID and keeps VMs running through Apple’s Virtualization framework. Guest commands and file transfers use OpenSSH directly from the host.

```mermaid
flowchart LR
    CLI["spook"] -->|Local XPC| Service["spookd"]
    Service -->|Virtualization| Dev["dev · macOS"]
    Service -->|Virtualization| Build["build · macOS"]
    CLI -.->|OpenSSH| Dev
    CLI -.->|OpenSSH| Build
```

- **Capacity.** Up to two macOS guests can be active per host. Paused guests still occupy a slot. Linux guests share the host’s CPU, memory, storage and available subnets.
- **Networking.** Each guest gets a DHCP reservation on a separate vmnet NAT subnet. Host routing can still allow traffic between networks. Check routes and firewall rules before running untrusted workloads.

[Replay a Swift test run](https://spooktacular.io/#walkthrough) · [Explore the network demo](https://spooktacular.io/features/#network) · [Read the architecture guide](https://spooktacular.io/docs/documentation/spooktacular/architecture/)

<a id="support"></a>

## 🧰 Help and troubleshooting

| Symptom | First check |
| --- | --- |
| First boot timed out | Run `spook inspect dev`. If the VM is running, retry the SSH probe with `spook wait dev`. |
| Host key verification failed | Verify the guest fingerprint and check its [per-VM SSH alias](https://spooktacular.io/docs/documentation/spooktacular/guestaccess/) before changing trust records. |
| Shutdown timed out | Run `spook ps -a` and `spook logs dev --since 10m`. Forced power-off can lose data. |

Spooky Labs maintains Spooktacular. Read the [support guide](SUPPORT.md), [ask the community](https://github.com/Spooky-Labs/spooktacular/discussions/categories/q-a) or [report a bug](https://github.com/Spooky-Labs/spooktacular/issues/new?template=bug.yml). Include the CLI version, host and guest versions, and a minimal example with private details removed. [Report vulnerabilities privately](SECURITY.md). Follow our [OpenSSF Best Practices assessment](https://www.bestpractices.dev/en/projects/18280).

<a id="contribute"></a>

## 🤝 Contribute

[![OpenSSF Best Practices](https://www.bestpractices.dev/projects/18280/badge)](https://www.bestpractices.dev/en/projects/18280)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/Spooky-Labs/spooktacular/badge)](https://scorecard.dev/viewer/?uri=github.com/Spooky-Labs/spooktacular)

- **Code.** Read the [contributing guide](CONTRIBUTING.md) and [code of conduct](CODE_OF_CONDUCT.md). Run `swift test` for Swift changes and describe live guest checks separately.
- **Docs and design.** [Flag a confusing step](https://github.com/Spooky-Labs/spooktacular/issues/new?template=documentation.md) or [report an accessibility barrier](https://github.com/Spooky-Labs/spooktacular/issues/new?template=accessibility.yml). Include the command or page and what you expected. See the [accessibility guide](ACCESSIBILITY.md).
- **Ideas.** [Suggest a feature](https://github.com/Spooky-Labs/spooktacular/issues/new?template=feature.yml) or [share a workflow](https://github.com/Spooky-Labs/spooktacular/discussions/categories/show-and-tell).

<details>
<summary>Build, test and generate DocC locally</summary>

Use Xcode 27, Ruby 3.3 and Bundler on an Apple Silicon Mac with macOS 27 or later. From the repository root, run the following commands.

```sh
bundle install
bundle exec fastlane mac build
bundle exec fastlane mac test
bundle exec fastlane mac docc
open build/Documentation/Spooktacular.doccarchive
```

Swift Testing runs through SwiftPM with simulated guest operations. Booting a VM requires a signed daemon with Virtualization and vmnet entitlements. The [DocC guide](Documentation/README.md) covers the Swift reference, interactive tutorial and static website export.

For maintainers, the [release workflow](.github/workflows/release.yml) uses Fastlane Match and notarization. Local notarization uses `FL_NOTARIZE_KEYCHAIN_PROFILE` or the `APPLE_API_ISSUER_ID`, `APPLE_API_KEY_ID` and `APPLE_API_KEY_P8` environment variables. Follow the [release checklist](docs/homebrew.md#maintainer-checklist) and keep credentials out of pull requests.

</details>

## 📋 Changelog

[v0.5.0](https://github.com/Spooky-Labs/spooktacular/releases/tag/v0.5.0) adds [independent APFS storage](docs/ec2-storage.md) for persistent VMs. Move an existing guest with its snapshots, detach it without deleting its files and register it on a compatible Mac.

[v0.4.5](https://github.com/Spooky-Labs/spooktacular/releases/tag/v0.4.5) adds [concurrent guest statistics](docs/swift-concurrency.md), cancellable service requests for async commands and field-specific recipe errors.

[v0.4.4](https://github.com/Spooky-Labs/spooktacular/releases/tag/v0.4.4) adds GitHub build attestations, editor validation for environment recipes and a dashboard recording.

[v0.4.3](https://github.com/Spooky-Labs/spooktacular/releases/tag/v0.4.3) moves the CLI and daemon to Swift 6. `spook doctor` reports the host MTU without warning about jumbo frames. Recipe failures identify the HTTPS endpoint to check inside the guest.

[v0.4.2](https://github.com/Spooky-Labs/spooktacular/releases/tag/v0.4.2) moves signature verification into the installer for Homebrew 7, reports the host MTU in `spook doctor` and checks guest HTTPS before downloading recipe software.

[v0.4.1](https://github.com/Spooky-Labs/spooktacular/releases/tag/v0.4.1) adds SSH host key rotation for prepared Mac clones, scripted SSH shutdown, explicit shell commands and installer recovery.

[v0.4.0](https://github.com/Spooky-Labs/spooktacular/releases/tag/v0.4.0) introduced composable environments, signed OCI recipes, sparse boot disks, independent volumes and read-only shares. [All releases](https://github.com/Spooky-Labs/spooktacular/releases) · [Roadmap](ROADMAP.md)

## 📄 License

[MIT License](LICENSE) © 2026 [Spooky Labs Inc.](https://spookylabs.ai/) · [Contributors](https://github.com/Spooky-Labs/spooktacular/graphs/contributors) · [Third-party notices](docs/ThirdPartyNotices.txt) · [Cite this project](CITATION.cff)

---

Made with 🌲🌲🌲 in Cascadia
