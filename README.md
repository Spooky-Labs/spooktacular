![Spooktacular — macOS VMs on Apple Silicon. spookylabs$ spook run dev starts a VM on the Mac mini host.](Documentation/Assets/banner.svg)

# Spooktacular 👻

**Run macOS and ARM64 Linux VMs from the terminal on Apple Silicon.** Keep a development VM running while you create a clean builder for each job. Close the terminal, disconnect from EC2 Mac, then come back to the same running guests.

[![Latest release](https://img.shields.io/github/v/release/Spooky-Labs/spooktacular?color=006b53)](https://github.com/Spooky-Labs/spooktacular/releases/latest)
[![Build and Swift tests](https://github.com/Spooky-Labs/spooktacular/actions/workflows/release.yml/badge.svg?branch=main&event=push)](https://github.com/Spooky-Labs/spooktacular/actions/workflows/release.yml?query=branch%3Amain+event%3Apush)
[![Documentation checks](https://github.com/Spooky-Labs/spooktacular/actions/workflows/docs.yml/badge.svg?branch=main)](https://github.com/Spooky-Labs/spooktacular/actions/workflows/docs.yml)
[![MIT license](https://img.shields.io/github/license/Spooky-Labs/spooktacular?color=006b53)](LICENSE)

[Install](#install) · [First VM](#quick-start) · [Clean builds](#workflows) · [First boot](#first-boot) · [EC2 Mac](#storage) · [Multiple Macs](#multiple-macs) · [Commands](#commands) · [Documentation](Documentation/README.md) · [DeepWiki](https://deepwiki.com/Spooky-Labs/spooktacular)

**Upgrading from an older release?** [Check installer and runner changes](Documentation/Guides/Migration.md) before installing the [latest signed package](https://github.com/Spooky-Labs/spooktacular/releases/latest). First-boot setup now uses Bash scripts. You choose how to connect, transfer files and check when a job is ready.

<a id="install"></a>

## 📦 Install on the host

Use an **Apple Silicon Mac running macOS 27 or later**. Allow space for Apple’s restore image, the installed system and guest writes. The default macOS disk grows with use up to 64 GiB.

Run Homebrew from the account that will manage the VMs. The installer may ask for your **Mac login password** to install the signed package and configure the system service. Keep `brew` and `spook` running as the operator.

```sh
brew install --cask spooky-labs/tap/spooktacular
spook service status
spook doctor
```

Look for `spookd` online and passing virtualization and networking checks. Resolve failures before creating a guest. If you already use the standalone ZIP, keep that installation in place. The package cannot take it over.

Already running 0.8.2 or later? Use `spook doctor --upgrade` before your next update to find guests and pending work that would block installation.

[Verify a download](SECURITY.md#verify-a-download) · [Install the signed package](Documentation/Reference/Homebrew.md#install-the-package-directly) · [Retry an interrupted install](Documentation/Reference/Homebrew.md#retry-an-interrupted-installation) · [Upgrade or uninstall](Documentation/Reference/Homebrew.md#upgrades-removal-and-vm-data)

<a id="quick-start"></a>

## 🚀 Boot your first Mac

Choose an unused name. `create` downloads a compatible restore image if needed and installs macOS. The VM stays stopped until `run`. On first boot, choose a new password for the guest’s `developer` account.

```sh
spook create dev
spook run dev
spook ps
spook ip dev
```

`spook ps` shows the running VM. `spook ip` prints its reserved address, even when the VM is stopped. Give macOS time to start Remote Login.

**Want a shell?** From the host, run `ssh "developer@$(spook ip dev)"`. Verify the guest fingerprint through an independent trusted channel before accepting it. Run `sw_vers` inside the guest, then `exit`. Your VM keeps running.

When you’re done, request a clean shutdown and check for `stopped`. If the guest asks for confirmation, finish shutdown inside macOS. A forced stop can lose unsaved work.

```sh
spook stop dev
spook ps -a
```

<a id="workflows"></a>

## 🌱 Give each build a clean Mac

Capture the base **before its first boot**. Each clone gets its own writable disk overlay, machine identity and network reservation. A template made after login can copy credentials and SSH host keys.

![An unbooted Mac template branches into two independent builders.](Documentation/Assets/template.svg)

```sh
spook create base
spook template create clean --from base
spook create job --from clean --ephemeral
spook run job
```

Collect the build output before you run `spook stop job`. Shutdown deletes the ephemeral VM. The `clean` template is ready for another job. For a long-lived guest, leave off `--ephemeral`.

[Keep data across rebuilds](Documentation/Guides/Storage.md#keep-data-separate) · [Save and restore a snapshot](Documentation/Guides/Storage.md) · [Import an ARM64 Linux disk](Documentation/Guides/Linux.md)

**v0.11.1** keeps custom addresses when you [change network modes](Documentation/Guides/GuestAccess.md#choose-a-guest-network) and checks VM configurations before disk suspend.

**Use disk suspend only on disposable guests.** An unexpected VM exit can lose unsaved work. [Pause or shut down safely](Documentation/Guides/Lifecycle.md) or follow the [isolated suspend test](Documentation/Testing/EC2Retest.md#test-disk-suspend-on-a-disposable-guest).

<a id="first-boot"></a>

## 🧰 Prepare a guest before it boots

![The host stages a Bash script or a public key on the stopped guest disk.](Documentation/Assets/first-boot.svg)

For a fresh macOS restore or an unbooted clone, save this example as `setup.sh` on the host. It records the guest OS version in the guest root account’s home directory.

```bash
set -eu
/usr/bin/sw_vers > /private/var/root/build-os.txt
```

```sh
spook create worker --user-data ./setup.sh
spook run worker
```

The signed writer may request host administrator approval. The script runs once as **guest root** after the account and home directory exist. Keep secrets out of the file. Startup can finish before setup does. In the guest, check the result and the file it produced.

```sh
sudo cat /private/var/db/com.spooktacular.user-data/exit-code
sudo cat /private/var/root/build-os.txt
```

Look for exit code `0` and the guest’s macOS version. For unattended work, have the script report its own result. Add `--no-remote-login` at creation if you don’t need a shell.

Stop `worker` before moving on if you need the slot for another guest. For key-based access, use `spook create keyed --offline-keys --ssh-key ~/.ssh/id_ed25519.pub`. Keep the private key on the host. [Set up access, verify identity and revoke a key](Documentation/Guides/GuestAccess.md).

<a id="environments"></a>

## 🧩 Prepare a runner

![The host stages github-runner.sh on disk. The guest installs the runner as the initial user at first boot.](Documentation/Assets/runner.svg)

Choose a [GitHub Actions or GitLab script](examples/README.md). Review its download URL and checksum, then run these commands from the repository root.

```sh
spook create build --user builder --user-data ./examples/github-runner.sh
spook run build
```

User data starts as guest root. Both scripts switch to the initial guest user before downloading software. [Check the installation](Documentation/Guides/RunnerSetup.md#verify-before-registering), then register the runner separately. Keep registration tokens out of scripts and templates.

<a id="storage"></a>

## 💾 Run on EC2 Mac

Start with the default library on root EBS. If you need to restore one VM while another keeps working, consider a separate APFS volume per VM.

![Two guests use separate boot disks so one can stay online during recovery of the other.](Documentation/Assets/guest-storage.svg)

Check each prepared mount with `spook doctor --storage /Volumes/SpookA`, substituting its actual mount point. From 0.8.2, this shows the APFS UUID, checks the private folder owner and mode, and asks the service to list it. Verify writes and recovery with disposable data. If the service cannot access the volume, keep the library on root EBS.

[Deploy on AWS](Documentation/Guides/AWS.md) · [Test separate EBS disks](Documentation/Testing/EC2Storage.md) · [Benchmark your setup](Documentation/Testing/Benchmarking.md) · [Test a candidate build](Documentation/Testing/EC2Retest.md)

<a id="multiple-macs"></a>

## 🖥️ Use more than one Mac

Use the public CLI to [share a VM template through a private OCI registry](Documentation/Guides/Registry.md). Publish once and clone from the approved digest on each compatible Mac. Every clone gets a separate VM identity.

For coordinated scheduling, the public Mac package includes `spook connect`. Get both companion products from [Downloads](https://spooktacular.io/downloads/).

- [Spooktacular Server](https://spooktacular.io/server/) runs on Linux arm64 or amd64. Pull it with `docker pull ghcr.io/spooky-labs/spooktacular-server:v0.3.0`. [Enroll one Mac](Documentation/Guides/Server.md) before adding more hosts.
- [Spooktacular Desktop](https://spooktacular.io/desktop/) is a signed and notarized beta for Apple Silicon Macs. Open it to try the offline demo. [Connect as a viewer](Documentation/Guides/Desktop.md) or use operator access to [preview a YAML or TOML launch](Documentation/Guides/LaunchTemplates.md).

<a id="architecture"></a>

## 🧭 How it works

![A local XPC request starts a guest through spookd. The terminal is free while the VM runs.](Documentation/Assets/run.svg)

- **On the host**, `spook` and the non-root `spookd` service verify each other’s signatures over local XPC. The service checks the operator’s user ID and manages guests through Apple’s Virtualization framework.
- **On the guest**, macOS runs any staged setup. You choose the client for commands, file transfers and readiness checks. Neither host process opens a guest SSH session.
- **Per Mac**, two macOS guests can be active. Paused guests and in-progress macOS installations count toward the limit. ARM64 Linux guests share the remaining resources. Each guest gets a DHCP reservation on a separate NAT subnet. Check routing and firewall rules before running untrusted workloads.

[Explore the interactive layout](https://spooktacular.io/#layout) · [Follow a command through the code](Documentation/Architecture/Overview.md) · [Review the trust boundaries](SECURITY.md#trust-boundaries)

<a id="commands"></a>

## ⌨️ Operate a running host

Run `spook top` for the dashboard or `spook ps -a --json` for a script. Press Return in the dashboard to show the selected guest’s address. [Replay the dashboard](Documentation/Assets/top.cast) with `asciinema play top.cast`.

| Question | Host command |
| --- | --- |
| What changed? | `spook events --json` |
| Why did a VM stop? | `spook inspect dev` and `spook logs dev --since 10m` |
| Where is the space going? | `spook system df` |
| How busy is the host? | `spook stats` |

<details>
<summary>All commands by task</summary>

For an installed release, use `spook --help`. Prefix each command with `spook`. Open any entry for arguments, options and defaults.

| Task | Commands |
| --- | --- |
| Host readiness | [`info`](Documentation/Reference/GeneratedCommands.md#spook-info) · [`doctor`](Documentation/Reference/GeneratedCommands.md#spook-doctor) · [`service status`](Documentation/Reference/GeneratedCommands.md#spook-service-status) |
| [Server](Documentation/Guides/Server.md) | [`connect run`](Documentation/Reference/GeneratedCommands.md#spook-connect-run) · [`connect install`](Documentation/Reference/GeneratedCommands.md#spook-connect-install) · [`connect status`](Documentation/Reference/GeneratedCommands.md#spook-connect-status) · [`connect uninstall`](Documentation/Reference/GeneratedCommands.md#spook-connect-uninstall) |
| Defaults and profiles | [`config list`](Documentation/Reference/GeneratedCommands.md#spook-config-list) · [`config set`](Documentation/Reference/GeneratedCommands.md#spook-config-set) · [`config unset`](Documentation/Reference/GeneratedCommands.md#spook-config-unset) |
| Installation | [`install cancel`](Documentation/Reference/GeneratedCommands.md#spook-install-cancel) |
| Restore images | [`image pull`](Documentation/Reference/GeneratedCommands.md#spook-image-pull) · [`image list`](Documentation/Reference/GeneratedCommands.md#spook-image-list) · [`image rm`](Documentation/Reference/GeneratedCommands.md#spook-image-rm) |
| [OCI templates](Documentation/Guides/Registry.md) | [`image push`](Documentation/Reference/GeneratedCommands.md#spook-image-push) · [`image pull`](Documentation/Reference/GeneratedCommands.md#spook-image-pull) · [`image inspect`](Documentation/Reference/GeneratedCommands.md#spook-image-inspect) · [`image cache`](Documentation/Reference/GeneratedCommands.md#spook-image-cache) · [`image prune`](Documentation/Reference/GeneratedCommands.md#spook-image-prune) · [`create --from`](Documentation/Reference/GeneratedCommands.md#spook-create) |
| VM lifecycle | [`create`](Documentation/Reference/GeneratedCommands.md#spook-create) · [`run`](Documentation/Reference/GeneratedCommands.md#spook-run) · [`pause`](Documentation/Reference/GeneratedCommands.md#spook-pause) · [`suspend`](Documentation/Reference/GeneratedCommands.md#spook-suspend) · [`resume`](Documentation/Reference/GeneratedCommands.md#spook-resume) · [`restart`](Documentation/Reference/GeneratedCommands.md#spook-restart) · [`stop`](Documentation/Reference/GeneratedCommands.md#spook-stop) · [`rm`](Documentation/Reference/GeneratedCommands.md#spook-rm) |
| Inventory and networking | [`ps`](Documentation/Reference/GeneratedCommands.md#spook-ps) · [`inspect`](Documentation/Reference/GeneratedCommands.md#spook-inspect) · [`ip`](Documentation/Reference/GeneratedCommands.md#spook-ip) · [`network list`](Documentation/Reference/GeneratedCommands.md#spook-network-list) · [`network set`](Documentation/Reference/GeneratedCommands.md#spook-network-set) |
| Observability | [`top`](Documentation/Reference/GeneratedCommands.md#spook-top) · [`stats`](Documentation/Reference/GeneratedCommands.md#spook-stats) · [`logs`](Documentation/Reference/GeneratedCommands.md#spook-logs) · [`events`](Documentation/Reference/GeneratedCommands.md#spook-events) |
| Reusable guests | [`template create`](Documentation/Reference/GeneratedCommands.md#spook-template-create) · [`template list`](Documentation/Reference/GeneratedCommands.md#spook-template-list) · [`template rm`](Documentation/Reference/GeneratedCommands.md#spook-template-rm) |
| Rollback | [`snapshot create`](Documentation/Reference/GeneratedCommands.md#spook-snapshot-create) · [`snapshot list`](Documentation/Reference/GeneratedCommands.md#spook-snapshot-list) · [`snapshot restore`](Documentation/Reference/GeneratedCommands.md#spook-snapshot-restore) · [`snapshot rm`](Documentation/Reference/GeneratedCommands.md#spook-snapshot-rm) |
| VM placement | [`storage move`](Documentation/Reference/GeneratedCommands.md#spook-storage-move) · [`storage detach`](Documentation/Reference/GeneratedCommands.md#spook-storage-detach) · [`storage attach`](Documentation/Reference/GeneratedCommands.md#spook-storage-attach) |
| Disks and data volumes | [`disk inspect`](Documentation/Reference/GeneratedCommands.md#spook-disk-inspect) · [`volume create`](Documentation/Reference/GeneratedCommands.md#spook-volume-create) · [`volume list`](Documentation/Reference/GeneratedCommands.md#spook-volume-list) · [`volume rm`](Documentation/Reference/GeneratedCommands.md#spook-volume-rm) |
| Space and cleanup | [`system df`](Documentation/Reference/GeneratedCommands.md#spook-system-df) · [`system prune`](Documentation/Reference/GeneratedCommands.md#spook-system-prune) |

`spook system prune` previews unused restore images. Add `--yes` to remove them. `spook rm` deletes a stopped guest and its snapshots. To unregister a guest on a dedicated volume and keep its files, use `spook storage detach`.

</details>

<a id="support"></a>

## 🩺 Get help

[Diagnose a failed start](SUPPORT.md) · [Ask a question](https://github.com/Spooky-Labs/spooktacular/discussions/categories/q-a) · [Report a bug](https://github.com/Spooky-Labs/spooktacular/issues/new?template=bug.yml) · [Report a vulnerability privately](SECURITY.md)

<a id="contribute"></a>

## 🤝 Contribute

[![OpenSSF Best Practices](https://www.bestpractices.dev/projects/18280/badge)](https://www.bestpractices.dev/en/projects/18280)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/Spooky-Labs/spooktacular/badge)](https://scorecard.dev/viewer/?uri=github.com/Spooky-Labs/spooktacular)

- **Code.** Read the [contributing guide](CONTRIBUTING.md) and [code of conduct](CODE_OF_CONDUCT.md). Run `swift test` for Swift changes and describe live guest checks separately.
- **Docs and design.** [Flag a confusing step](https://github.com/Spooky-Labs/spooktacular/issues/new?template=documentation.yml) or [report an accessibility barrier](https://github.com/Spooky-Labs/spooktacular/issues/new?template=accessibility.yml). Include the command or page and what you expected. See the [accessibility guide](ACCESSIBILITY.md).
- **Ideas.** [Suggest a feature](https://github.com/Spooky-Labs/spooktacular/issues/new?template=feature.yml) or [share a workflow](https://github.com/Spooky-Labs/spooktacular/discussions/categories/show-and-tell).

[Build and test locally](CONTRIBUTING.md#build-locally) · [Browse the roadmap](ROADMAP.md) · [Explore the implementation](https://spooktacular.io/docs/documentation/spookcore/)

<a id="changelog"></a>

## 📋 Releases

[Browse the changelog](https://spooktacular.io/changelog/) or read the [release history on GitHub](https://github.com/Spooky-Labs/spooktacular/releases).

[Get the latest stable release](https://github.com/Spooky-Labs/spooktacular/releases/latest) for the signed macOS package, matching checksum and release-specific test plan. [Check first-boot scripts and offline keys on EC2 Mac](Documentation/Testing/EC2Retest.md#verify-offline-public-keys).

## 📄 License

[MIT License](LICENSE) © 2026 [Spooky Labs Inc.](https://spookylabs.ai/) · [Contributors](https://github.com/Spooky-Labs/spooktacular/graphs/contributors) · [Third-party notices](Installer/Resources/ThirdPartyNotices.txt) · [Cite this project](CITATION.cff) · [Press kit](https://spooktacular.io/press/)

---

Made with 🌲🌲🌲 in Cascadia
