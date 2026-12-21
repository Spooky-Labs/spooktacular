![Spooktacular — macOS VMs on Apple Silicon. spookylabs$ spook run dev starts a VM on the Mac mini host.](docs/assets/banner.svg)

# Spooktacular 👻

**Run macOS VMs from the terminal on Apple Silicon.** Keep a development VM running while you create a clean builder for each job. Close the terminal, disconnect from EC2 Mac, then come back to the same running guests.

[![Latest release](https://img.shields.io/github/v/release/Spooky-Labs/spooktacular?color=006b53)](https://github.com/Spooky-Labs/spooktacular/releases/latest)
[![Build and Swift tests](https://github.com/Spooky-Labs/spooktacular/actions/workflows/release.yml/badge.svg?branch=main&event=push)](https://github.com/Spooky-Labs/spooktacular/actions/workflows/release.yml?query=branch%3Amain+event%3Apush)
[![Documentation checks](https://github.com/Spooky-Labs/spooktacular/actions/workflows/docs.yml/badge.svg?branch=main)](https://github.com/Spooky-Labs/spooktacular/actions/workflows/docs.yml)
[![MIT license](https://img.shields.io/github/license/Spooky-Labs/spooktacular?color=006b53)](LICENSE)

[Install](#install) · [First VM](#quick-start) · [Clean builds](#workflows) · [First boot](#first-boot) · [EC2 Mac](#storage) · [Commands](#commands) · [Documentation](Documentation/README.md)

**Upgrading to 0.6?** [Check your automation](docs/migration.md) before installing the [latest signed package](https://github.com/Spooky-Labs/spooktacular/releases/latest). Spooktacular now handles VM lifecycle and first-boot setup. You choose how to connect, transfer files and check when a job is ready.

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

[Verify a download](SECURITY.md#verify-a-download) · [Install a package or ZIP](docs/homebrew.md#install-the-package-directly) · [Retry an interrupted install](docs/homebrew.md#retry-an-interrupted-installation) · [Upgrade or uninstall](docs/homebrew.md#upgrades-removal-and-vm-data)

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

![An unbooted Mac template branches into two independent builders.](docs/assets/template.svg)

```sh
spook create base
spook template create clean --from base
spook create job --from clean --ephemeral
spook run job
```

Collect the build output before you run `spook stop job`. Shutdown deletes the ephemeral VM. The `clean` template is ready for another job. For a long-lived guest, leave off `--ephemeral`.

[Keep data across rebuilds](Environments/README.md#keep-data-separate) · [Save and restore a snapshot](Documentation/Storage.md) · [Import an ARM64 Linux disk](Documentation/Linux.md)

<a id="first-boot"></a>

## 🧰 Prepare a guest before it boots

![The host stages a Bash script or a public key on the stopped guest disk.](docs/assets/first-boot.svg)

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

Stop `worker` before moving on if you need the slot for another guest. For key-based access, use `spook create keyed --offline-keys --ssh-key ~/.ssh/id_ed25519.pub`. Keep the private key on the host. [Set up access, verify identity and revoke a key](Documentation/GuestAccess.md).

<a id="environments"></a>

## 🧩 Prepare a runner

![A reviewed recipe is staged on disk and runs as the initial guest user on first boot.](docs/assets/recipe.svg)

[Choose a GitHub Actions, GitLab or OpenClaw recipe](Environments/README.md). Verify the file against its release, inspect the commands and review inherited steps. Runner registration and build tools such as Xcode are separate.

Run a reviewed macOS recipe on a fresh VM. The initial guest user runs the steps at first boot. Check the guest result before registering the runner.

```sh
spook environment inspect github-runner.json
```

After reviewing the output, run the recipe on the host.

```sh
spook environment run github-runner.json --name build
```

<a id="storage"></a>

## 💾 Run on EC2 Mac

Start with the default library on root EBS. If you need to restore one VM while another keeps working, consider a separate APFS volume per VM.

![Two guests use separate boot disks so one can stay online during recovery of the other.](docs/assets/guest-storage.svg)

Check each prepared mount with `spook doctor --storage /Volumes/SpookA`, substituting its actual mount point. This checks service read access. Verify writes and recovery with disposable data. If the service cannot access the volume, keep the library on root EBS.

[Deploy on AWS](Documentation/AWS.md) · [Test separate EBS disks](docs/ec2-storage.md) · [Benchmark your setup](Documentation/Benchmarking.md) · [Test a candidate build](docs/ec2-retest.md)

<a id="architecture"></a>

## 🧭 How it works

![A local XPC request starts a guest through spookd. The terminal is free while the VM runs.](docs/assets/run.svg)

- **On the host**, `spook` and the non-root `spookd` service verify each other’s signatures over local XPC. The service checks the operator’s user ID and manages guests through Apple’s Virtualization framework.
- **On the guest**, macOS runs any staged setup. You choose the client for commands, file transfers and readiness checks. Neither host process opens a guest SSH session.
- **Per Mac**, two macOS guests can be active. Paused guests and in-progress macOS installations count toward the limit. ARM64 Linux guests share the remaining resources. Each guest gets a DHCP reservation on a separate NAT subnet. Check routing and firewall rules before running untrusted workloads.

[Explore the interactive layout](https://spooktacular.io/#layout) · [Follow a command through the code](Documentation/Architecture.md) · [Review the trust boundaries](SECURITY.md#trust-boundaries)

<a id="commands"></a>

## ⌨️ Operate a running host

Run `spook top` for the dashboard or `spook ps -a --json` for a script. Press Return in the dashboard to show the selected guest’s address. [Replay the dashboard](docs/assets/top.cast) with `asciinema play top.cast`.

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
| Host readiness | [`info`](docs/commands.md#spook-info) · [`doctor`](docs/commands.md#spook-doctor) · [`service status`](docs/commands.md#spook-service-status) |
| Defaults and profiles | [`config list`](docs/commands.md#spook-config-list) · [`config set`](docs/commands.md#spook-config-set) · [`config unset`](docs/commands.md#spook-config-unset) |
| Installation | [`install cancel`](docs/commands.md#spook-install-cancel) |
| Restore images | [`image pull`](docs/commands.md#spook-image-pull) · [`image list`](docs/commands.md#spook-image-list) · [`image rm`](docs/commands.md#spook-image-rm) |
| VM lifecycle | [`create`](docs/commands.md#spook-create) · [`run`](docs/commands.md#spook-run) · [`pause`](docs/commands.md#spook-pause) · [`resume`](docs/commands.md#spook-resume) · [`restart`](docs/commands.md#spook-restart) · [`stop`](docs/commands.md#spook-stop) · [`rm`](docs/commands.md#spook-rm) |
| Inventory and networking | [`ps`](docs/commands.md#spook-ps) · [`inspect`](docs/commands.md#spook-inspect) · [`ip`](docs/commands.md#spook-ip) · [`network list`](docs/commands.md#spook-network-list) |
| Observability | [`top`](docs/commands.md#spook-top) · [`stats`](docs/commands.md#spook-stats) · [`logs`](docs/commands.md#spook-logs) · [`events`](docs/commands.md#spook-events) |
| Environment recipes | [`environment inspect`](docs/commands.md#spook-environment-inspect) · [`environment build`](docs/commands.md#spook-environment-build) · [`environment run`](docs/commands.md#spook-environment-run) · [`environment push`](docs/commands.md#spook-environment-push) · [`environment pull`](docs/commands.md#spook-environment-pull) |
| Reusable guests | [`template create`](docs/commands.md#spook-template-create) · [`template list`](docs/commands.md#spook-template-list) · [`template rm`](docs/commands.md#spook-template-rm) |
| Rollback | [`snapshot create`](docs/commands.md#spook-snapshot-create) · [`snapshot list`](docs/commands.md#spook-snapshot-list) · [`snapshot restore`](docs/commands.md#spook-snapshot-restore) · [`snapshot rm`](docs/commands.md#spook-snapshot-rm) |
| VM placement | [`storage move`](docs/commands.md#spook-storage-move) · [`storage detach`](docs/commands.md#spook-storage-detach) · [`storage attach`](docs/commands.md#spook-storage-attach) |
| Disks and data volumes | [`disk inspect`](docs/commands.md#spook-disk-inspect) · [`volume create`](docs/commands.md#spook-volume-create) · [`volume list`](docs/commands.md#spook-volume-list) · [`volume rm`](docs/commands.md#spook-volume-rm) |
| Space and cleanup | [`system df`](docs/commands.md#spook-system-df) · [`system prune`](docs/commands.md#spook-system-prune) |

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

[Get the latest stable release](https://github.com/Spooky-Labs/spooktacular/releases/latest) for the signed macOS package, matching checksum and release-specific test plan. [Check first-boot scripts and offline keys on EC2 Mac](docs/ec2-retest.md#verify-offline-public-keys).

## 📄 License

[MIT License](LICENSE) © 2026 [Spooky Labs Inc.](https://spookylabs.ai/) · [Contributors](https://github.com/Spooky-Labs/spooktacular/graphs/contributors) · [Third-party notices](docs/ThirdPartyNotices.txt) · [Cite this project](CITATION.cff) · [Press kit](https://spooktacular.io/press/)

---

Made with 🌲🌲🌲 in Cascadia
