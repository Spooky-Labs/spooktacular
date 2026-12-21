![Spooktacular — macOS VMs on Apple Silicon. spookylabs$ spook run dev starts a VM on the Mac mini host.](docs/assets/banner.svg)

# Spooktacular

Run macOS VMs on Apple Silicon from the terminal. Keep a development VM on the Xcode version you ship with and give each CI job a clean VM on the same host. You can disconnect from the host, reconnect later and pick up the build where you left it.

[![Latest release](https://img.shields.io/github/v/release/Spooky-Labs/spooktacular?color=006b53)](https://github.com/Spooky-Labs/spooktacular/releases/latest)
[![Build and Swift tests](https://github.com/Spooky-Labs/spooktacular/actions/workflows/release.yml/badge.svg?branch=main&event=push)](https://github.com/Spooky-Labs/spooktacular/actions/workflows/release.yml?query=branch%3Amain+event%3Apush)
[![Documentation checks](https://github.com/Spooky-Labs/spooktacular/actions/workflows/docs.yml/badge.svg?branch=main)](https://github.com/Spooky-Labs/spooktacular/actions/workflows/docs.yml)
[![MIT license](https://img.shields.io/github/license/Spooky-Labs/spooktacular?color=006b53)](LICENSE)

[Install](#install) · [Quick start](#quick-start) · [Workflows](#workflows) · [Commands](#commands) · [Docs](https://spooktacular.io/docs/) · [Preview VM layout](https://spooktacular.io/#layout) · [Contribute](#contribute)

Spooktacular runs on a local Mac or a dedicated EC2 Mac. Each host supports **two active macOS VMs** plus ARM64 Linux guests as resources allow. The CLI and background service run on the host. Prepare a guest with a Bash script or public key before first boot. SSH is optional for a script-only guest.

| What you want to do | Where to start |
| --- | --- |
| Run setup without SSH | [Write a script to the stopped guest](#first-boot) |
| Run a command and keep your shell | [Start a VM](#quick-start) and use `spook exec` |
| Reproduce a build on a clean machine | [Clone a template](#workflows) and discard the guest on shutdown |
| Install a runner or an agent | [Apply a recipe](#environments) for GitHub Actions, GitLab or OpenClaw |
| Deploy on an EC2 Mac | [Compare EBS layouts and check service access](https://spooktacular.io/docs/documentation/spooktacular/aws/) |
| Benchmark on AWS | [Compare host and VM performance on the same EBS volume](https://spooktacular.io/docs/documentation/spooktacular/benchmarking/) |
| Review the trust boundaries | [Trace a command](#architecture) and [verify a release](SECURITY.md#verify-a-download) |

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

Run these commands on the Mac that will host the VM.

**1. Install macOS.** On the host, choose an unused name such as `dev`. `spook create` downloads a compatible restore image from Apple if needed, installs macOS and leaves the VM stopped. Allow time for the download and installation.

```sh
spook create dev
```

**2. Boot and sign in.** Enter a new password for the guest’s `developer` account. Once SSH responds, verify the guest’s fingerprint through a trusted channel before accepting it. Enter the guest password to log in.

```sh
spook run dev --wait
spook ssh dev
```

Inside the VM, run `sw_vers` to check the macOS version. Type `exit` to return to the host. The VM keeps running after you disconnect.

**3. Check in from another terminal on the host.** List active VMs and check the address reserved for `dev`.

```sh
spook ps
spook ip dev
```

Once you have [installed a public key](#first-boot) and verified the host fingerprint, `spook exec dev -- sw_vers` runs a command without opening an interactive shell. For an existing password-only guest, see [provisioning](https://spooktacular.io/docs/documentation/spooktacular/guestaccess/).

**4. Shut down when you're done.** Request a native shutdown, then check for `stopped`. Your disk stays available for the next `spook run dev`.

```sh
spook stop dev
spook ps -a
```

macOS can wait for confirmation. If the request times out after 120 seconds and the guest is still running, `spook stop dev --ssh` asks macOS to shut down from inside the VM. It can prompt for the guest’s administrator password. For unattended shutdown, use the [CI example](#workflows). A timeout never forces power off. [Shutdown guide](https://spooktacular.io/docs/documentation/spooktacular/lifecycle/)

<details>
<summary>What happens during a native shutdown?</summary>

<p align="center">
  <img src="docs/assets/shutdown.svg" width="600" alt="spook stop asks macOS to shut down. The guest may request confirmation before the service receives guestDidStop." />
</p>

Apple’s Virtualization framework delivers the request to the guest. Run `spook ps -a` to confirm the VM stopped. Reserve `--force` for recovery when losing unsaved data is acceptable.

</details>

<a id="first-boot"></a>

## Prepare a Mac before it boots

Use a fresh macOS restore or a template captured before its first boot. The signed writer needs administrator access on the host. It can install a script, public keys or both.

<p align="center">
  <img src="docs/assets/first-boot.svg" width="490" alt="A Bash script and a public key are written to the guest Data volume before the VM starts.">
</p>

**Run a trusted Bash script without SSH.** Save your commands as `setup.sh` on the host, then run the following commands.

```sh
spook create worker --user-data ./setup.sh --no-remote-login
spook run worker
```

Set the guest password at first boot. The guest runs the script once as root after the account and home directory exist. Startup can finish before the script does. Have the script report its result and handle network retries. Keep credentials out of the file. [Check script status and configure unattended startup](https://spooktacular.io/docs/documentation/spooktacular/aws/).

**Install a public key for later use.** Leave Remote Login enabled. Add `--user-data ./setup.sh` to the create command if you also want to run a script.

```sh
spook create keyed --ssh-key ~/.ssh/id_ed25519.pub --offline-keys
spook run keyed
```

Keep the private key on the host. When SSH is available, run `spook ssh keyed` and verify the guest fingerprint independently before accepting it. Use `spook wait keyed --authenticated` for subsequent batch checks. [Read about key storage and revocation](https://spooktacular.io/docs/documentation/spooktacular/guestaccess/).

<a id="environments"></a>

## 🧩 Install runners and agents

[![OCI recipes](https://img.shields.io/badge/GHCR-signed_recipes-006b53)](https://github.com/Spooky-Labs/spooktacular/pkgs/container/spooktacular)

An **environment** is a JSON recipe with installation steps and checks. Spooktacular runs them over SSH inside the guest. You supply the OS and connect the software to your account after installation. Each VM can use a different recipe.

| Download a v0.5.7 recipe | Guest | Next step |
| --- | --- | --- |
| [GitHub Actions Runner](https://github.com/Spooky-Labs/spooktacular/releases/download/v0.5.7/github-runner.json) | macOS 27 | Register the self-hosted runner with GitHub. |
| [GitLab Runner](https://github.com/Spooky-Labs/spooktacular/releases/download/v0.5.7/gitlab-runner.json) | macOS 27 | Register the runner and configure its user session. |
| [OpenClaw](https://github.com/Spooky-Labs/spooktacular/releases/download/v0.5.7/openclaw.json) | ARM64 Linux | Onboard the gateway with your own credentials. |

<p align="center">
  <img src="docs/assets/recipe.svg" width="600" alt="The host combines two JSON recipes. The build VM installs and checks the runner over SSH. Registration happens separately." />
</p>

### Set up a GitHub Actions runner

Download `github-runner.json` above and the [matching checksums](https://github.com/Spooky-Labs/spooktacular/releases/download/v0.5.7/environments.sha256) into the same directory. Verify the file and review the commands before running them.

```sh
grep '  github-runner.json$' environments.sha256 | shasum -a 256 -c -
spook environment inspect github-runner.json
```

On a trusted host-to-guest network, use an existing SSH public key whose private key is available to OpenSSH on the host. Provisioning accepts the first SSH host key for this VM and rejects later changes.

```sh
spook environment run github-runner.json --name build --ssh-key ~/.ssh/id_ed25519.pub
```

This creates and boots `build`, prompts for the initial guest password, installs the runner and runs the recipe checks. Connect with `spook ssh build`, then [register and start the runner](https://docs.github.com/en/actions/how-tos/manage-runners/self-hosted-runners/add-runners) from `~/actions-runner`. Install any build tools your jobs need, such as Xcode.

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

## ⌨️ Operate a running host

`spook ps` shows one snapshot. For a live dashboard, run **`spook top`** in a terminal. Select a VM with the arrow keys, press Return to open SSH or press Q to quit.

| Task | Command |
| --- | --- |
| Watch all guests, including stopped VMs | `spook ps -a --watch` |
| Export the inventory for a script | `spook ps -a --json` |
| Check a guest’s configuration and last error | `spook inspect dev` |
| Find a guest’s IP and check its subnet | `spook ip dev` · `spook network list` |
| Stream host-wide lifecycle events as JSON | `spook events --json` |
| Identify the OS on each running guest | `spook exec --all --timeout 30 -- uname -s` |
| Pause a VM, then resume it | `spook pause dev` · `spook resume dev` |
| Follow lifecycle events for one VM | `spook logs dev --since 10m --follow` |
| Sample up to two running guests at a time over SSH | `spook stats --guest` |
| Copy a local directory into a running guest | `spook cp ./src dev:src` |
| Check disk usage on the host | `spook system df` |

[Download the `spook top` recording](docs/assets/top.cast) for local replay with `asciinema play top.cast`.

Guest metrics and file transfers need trusted, noninteractive SSH access. `exec --all` visits running guests sequentially. For `exec`, a timeout stops the local SSH process. A remote job may continue. Use `spook --help` for a command list or `man spook` for examples and exit codes. [Full command reference](docs/commands.md) · [Manual](docs/spook.1)

<details>
<summary>All commands by task</summary>

Prefix each command with `spook`. Open any entry for arguments, options and defaults.

| Task | Commands |
| --- | --- |
| Host readiness | [`info`](docs/commands.md#spook-info) · [`doctor`](docs/commands.md#spook-doctor) · [`service status`](docs/commands.md#spook-service-status) |
| Defaults and profiles | [`config list`](docs/commands.md#spook-config-list) · [`config set`](docs/commands.md#spook-config-set) · [`config unset`](docs/commands.md#spook-config-unset) |
| Installation | [`install cancel`](docs/commands.md#spook-install-cancel) |
| Restore images | [`image pull`](docs/commands.md#spook-image-pull) · [`image list`](docs/commands.md#spook-image-list) · [`image rm`](docs/commands.md#spook-image-rm) |
| VM lifecycle | [`create`](docs/commands.md#spook-create) · [`run`](docs/commands.md#spook-run) · [`wait`](docs/commands.md#spook-wait) · [`pause`](docs/commands.md#spook-pause) · [`resume`](docs/commands.md#spook-resume) · [`restart`](docs/commands.md#spook-restart) · [`stop`](docs/commands.md#spook-stop) · [`rm`](docs/commands.md#spook-rm) |
| Inventory and networking | [`ps`](docs/commands.md#spook-ps) · [`inspect`](docs/commands.md#spook-inspect) · [`ip`](docs/commands.md#spook-ip) · [`network list`](docs/commands.md#spook-network-list) |
| Observability | [`top`](docs/commands.md#spook-top) · [`stats`](docs/commands.md#spook-stats) · [`logs`](docs/commands.md#spook-logs) · [`events`](docs/commands.md#spook-events) |
| Access and file transfer | [`account add`](docs/commands.md#spook-account-add) · [`provision`](docs/commands.md#spook-provision) · [`ssh`](docs/commands.md#spook-ssh) · [`exec`](docs/commands.md#spook-exec) · [`cp`](docs/commands.md#spook-cp) |
| Environment recipes | [`environment inspect`](docs/commands.md#spook-environment-inspect) · [`environment build`](docs/commands.md#spook-environment-build) · [`environment run`](docs/commands.md#spook-environment-run) · [`environment apply`](docs/commands.md#spook-environment-apply) · [`environment push`](docs/commands.md#spook-environment-push) · [`environment pull`](docs/commands.md#spook-environment-pull) |
| Reusable guests | [`template create`](docs/commands.md#spook-template-create) · [`template list`](docs/commands.md#spook-template-list) · [`template rm`](docs/commands.md#spook-template-rm) |
| Rollback | [`snapshot create`](docs/commands.md#spook-snapshot-create) · [`snapshot list`](docs/commands.md#spook-snapshot-list) · [`snapshot restore`](docs/commands.md#spook-snapshot-restore) · [`snapshot rm`](docs/commands.md#spook-snapshot-rm) |
| VM placement | [`storage move`](docs/commands.md#spook-storage-move) · [`storage detach`](docs/commands.md#spook-storage-detach) · [`storage attach`](docs/commands.md#spook-storage-attach) |
| Disks and data volumes | [`disk inspect`](docs/commands.md#spook-disk-inspect) · [`volume create`](docs/commands.md#spook-volume-create) · [`volume list`](docs/commands.md#spook-volume-list) · [`volume rm`](docs/commands.md#spook-volume-rm) |
| Space and cleanup | [`system df`](docs/commands.md#spook-system-df) · [`system prune`](docs/commands.md#spook-system-prune) |

`spook system prune` previews unused restore images. Add `--yes` to remove them. `spook rm` deletes a stopped guest and its snapshots. To unregister a guest on a dedicated volume and keep its files, use `spook storage detach`.

</details>

<a id="workflows"></a>

## 🛠️ Repeatable workflows

### Configure a build machine

Use `spook create --interactive` to explore the settings or save a profile for repeated builds. The last command previews the configuration without creating a VM.

```sh
spook config set profiles.ci.cpus 4
spook config set profiles.ci.memory 8G
spook create builder --profile ci --dry-run
```

Run `spook config list` to inspect defaults. Command flags take precedence over environment variables, then profile values and saved defaults. Use `spook image pull` to cache a restore image ahead of a build or pass a local IPSW to `create --ipsw`.

<details>
<summary><strong>Choose guest accounts and bootstrap software</strong></summary>

- Set the first Mac administrator with `create --user` and `--full-name`. Remote Login is enabled by default. `--no-remote-login` disables SSH, including the readiness probe and key provisioning. `--auto-login` requests graphical login and may expose the desktop to anyone with console access.
- To add a standard account, pipe the administrator password and the new password on separate lines to `spook account add dev --user tester --password-stdin`. This requires trusted key access and leaves the guest’s Remote Login policy unchanged.
- For a script or SSH key on a fresh disk, use [first-boot setup](#first-boot).
- For a one-time task over SSH, use `spook run dev --setup bootstrap.sh` with a stopped, key-provisioned guest. The host streams the script to `/bin/sh -se` as the guest user. A failed script leaves the VM running for inspection.

</details>

<details>
<summary><strong>Start an unattended macOS guest from CI</strong></summary>

Use `--no-input` or set `CI=true` to disable prompts. Use an existing SSH key pair on the host. The guest’s first SSH host key is accepted automatically, so use a trusted network. This example reads the initial guest password from a macOS Keychain entry named `spook-ci` that the session can access without a prompt. Substitute your secret provider as needed.

```sh
spook create ci --ssh-key ~/.ssh/id_ed25519.pub
security find-generic-password -s spook-ci -w | spook run ci --password-stdin --wait
spook exec ci -- sw_vers
security find-generic-password -s spook-ci -w | spook stop ci --ssh --password-stdin
```

On subsequent boots, use `spook run ci --wait-authenticated --timeout 120` with the verified host key and credentials available to the job. For a running guest, use `spook wait ci --authenticated`.

`--wait` checks for an SSH greeting. `spook exec` confirms authenticated access. The last command supplies the guest administrator password to sudo over verified SSH. Use `spook restart ci --ssh --password-stdin --wait` with the same pipe to restart a running VM. For a password-only guest, use [the provisioning guide](https://spooktacular.io/docs/documentation/spooktacular/guestaccess/) to add a key. Keep secrets out of arguments, recipes and templates.

</details>

<details>
<summary><strong>Make a disposable VM for each build</strong></summary>

<p align="center">
  <img src="docs/assets/template.svg" width="440" alt="One unbooted template creates two writable clones, job-01 and job-02." />
</p>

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

<p align="center">
  <img src="docs/assets/snapshot.svg" width="440" alt="A snapshot records the stopped VM’s disk and configuration so you can roll back the original guest." />
</p>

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

## 💾 Independent storage on EC2 Mac

Start with the root EBS volume. See [Deploy on AWS](https://spooktacular.io/docs/documentation/spooktacular/aws/) for capacity planning, shared library storage and macOS privacy checks.

> [!IMPORTANT]
> Check both volumes from the signed service before placing guests. Keep the default library on root EBS if access is denied. Validate snapshot recovery on disposable data before relying on it.

To test independent backups, attach two additional EBS volumes to the **host**. [Prepare both as APFS volumes](docs/ec2-storage.md) and check the mount points before creating either guest.

<p align="center">
  <img src="docs/assets/guest-storage.svg" width="440" alt="Two macOS guests with separate boot disks. SpookA stays online while the operator replaces SpookB." />
</p>

Run `spook doctor --storage /Volumes/SpookA` and repeat for the second mount. This checks whether the daemon can read each prepared directory. Test writes with two disposable guests. Stop at the first error.

```sh
spook create dev --storage /Volumes/SpookA
spook create build --storage /Volumes/SpookB
```

Each volume holds that guest’s boot disk, Mac identity and snapshots. Stop the guest and use `spook storage detach build --yes` to keep its files when moving it. `spook rm` deletes them.

For an existing stopped VM, `spook storage move` moves the VM and snapshots to a dedicated volume. After detaching it and remounting that disk on a compatible host, use `spook storage attach` to register it. Keep a backup and verify host compatibility before moving a production guest. The separate `storage.path` setting selects the library location on an empty, idle host. It never migrates existing guests.

[Recover one guest](https://spooktacular.io/docs/documentation/spooktacular/independentstorage/) · [Move an existing VM and verify the restore](docs/ec2-storage.md)

<a id="architecture"></a>

## 🧭 How it works

<p align="center">
  <img src="docs/assets/run.svg" width="600" alt="spook run dev sends a local XPC request to spookd. The guest starts and the prompt returns while the VM keeps running." />
</p>

**VM control.** `spook` sends local XPC requests to `spookd`, a non-root service managed by launchd. Both processes verify each other’s code signatures. The service checks the operator’s user ID and owns the VM through Apple’s Virtualization framework. Closing the terminal leaves the service running.

**Before boot.** For offline setup, the service mounts the new guest’s Data volume. The CLI authorizes a signed writer with sudo. Only the guest runs the script. The service ejects the disk before registering the VM.

**Guest access.** `spook ssh`, `exec` and `cp` connect from the host through OpenSSH. A successful start means the VM is running. `spook wait` checks the SSH greeting. A successful `spook exec dev -- id -un` confirms you can authenticate and run commands.

- **Capacity.** Up to two macOS guests can be active per host. Paused guests still occupy a slot. Linux guests share the host’s CPU, memory, storage and available subnets.
- **Networking.** Each guest gets a DHCP reservation on a separate vmnet NAT subnet. Host routing can still allow traffic between networks. Check routes and firewall rules before running untrusted workloads.

[Browse the Swift API](https://spooktacular.io/docs/documentation/spookcore/) · [Preview two guest networks](https://spooktacular.io/#layout) · [Read the architecture guide](https://spooktacular.io/docs/documentation/spooktacular/architecture/)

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

<a id="changelog"></a>

## 📋 Releases

[Get the latest stable release](https://github.com/Spooky-Labs/spooktacular/releases/latest) for the signed macOS package, matching checksum and release-specific test plan. [Check first-boot scripts and offline keys on EC2 Mac](docs/ec2-retest.md#verify-offline-public-keys).

## 📄 License

[MIT License](LICENSE) © 2026 [Spooky Labs Inc.](https://spookylabs.ai/) · [Contributors](https://github.com/Spooky-Labs/spooktacular/graphs/contributors) · [Third-party notices](docs/ThirdPartyNotices.txt) · [Cite this project](CITATION.cff) · [Press kit](https://spooktacular.io/press/)

---

Made with 🌲🌲🌲 in Cascadia
