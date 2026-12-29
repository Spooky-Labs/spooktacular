# 🔌 Move guest access into your own tools

This guide covers **v0.10.0**. For [v0.5.7](https://github.com/Spooky-Labs/spooktacular/tree/v0.5.7), use the [tagged command reference](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.7/docs/commands.md) with that release.

`spook` controls guest machines through a local service. Your CI system decides when the workload is ready. You can now prepare a fresh macOS guest with Remote Login disabled, or bring your own SSH client and credentials.

![Stage a script or public key before starting macOS.](../Assets/first-boot.svg)

## Switch to the package installer

Starting with 0.8.0, Spooktacular ships one signed, notarized macOS installer. Homebrew users can [upgrade normally](../Reference/Homebrew.md#upgrades-removal-and-vm-data). Direct package users can install the new package over the old one after shutting down guests. Both paths preserve the original operator and service account.

If automation used the binary ZIP, replace extraction and `install.sh` with [package verification and installation](../Reference/Homebrew.md#install-the-package-directly). Use the matching `.pkg.sha256` checksum. GitHub Actions releases also include a `.sigstore.json` attestation bundle. GitHub’s automatic source archives contain source code.

**Already installed from a ZIP?** The package refuses to take over that installation. Keep the existing service and VM library intact, back up stopped VMs and test on a clean host. [Contact support](../../SUPPORT.md) before removing anything you need to retain.

## Replace environment recipes in 0.7

The `environment` commands and `run oci://…` shortcut were removed. The [0.6.0 guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.6.0/Environments/README.md) documents the old format. Existing VMs retain installed software.

1. Review inherited steps, install commands and checks in order. Convert them to one Bash script with explicit failure handling. A JSON file is not a Bash script.
2. **User data starts as guest root.** Recipes ran as the initial user. Follow the [runner examples](../../examples/README.md) to switch to `SPOOK_GUEST_USER` and its home before executing user commands.
3. Replace `spook environment run` with `spook create build --user-data ./setup.sh` followed by `spook run build`. Move `--password-stdin` and boot attachments to `run`.
4. Version scripts in your project and verify their origin before staging. Manage OCI publication and signature checks independently if you still need them. For Linux or existing VMs use your own deployment tools.

## Upgrade a connected Mac

If you use the private previews, [check compatible builds](Server.md#choose-a-starting-point) before upgrading. Pause scheduling and wait for work to finish. Upgrade Desktop and Server together. Desktop now uses gRPC over HTTP/2 for commands and launches as well as inventory. Retain the Desktop endpoint and device token. Check certificate trust, streaming and authorization through any proxy.

Keep the Mac’s enrollment and journal together. Stop an older standalone connector before starting `spook connect`. Verify fresh inventory and approved profiles before resuming scheduling.

## Before switching

1. Inventory guests with `spook ps -a`. Record how each job authenticates and how it detects success. Back up stopped guests before upgrading.
2. Check unbooted VMs for keys queued by older workflows. Spooktacular 0.6 no longer installs queued keys at runtime. Prepare a fresh clone with offline keys or arrange another way into the guest before switching.
3. Install the CLI and service from **the same build**. XPC protocol v2 rejects older peers. Run `spook service status` and `spook doctor` from the operator account. Include the commit when reporting a source build.

## Update automation

| Previous operation | In 0.10.0 |
| --- | --- |
| `spook ssh`, `spook exec`, `spook cp` | Get the reserved address with `spook ip NAME` and use your own client. |
| `spook wait`, `run --wait`, `restart --wait`, `--wait-authenticated` | Check VM state with `spook ps -a`. Give CI a deadline for a guest result, verified login or runner registration, depending on what the job needs. |
| `spook provision`, `account add`, `run --ssh-key` | Stage public keys at creation with `--offline-keys --ssh-key FILE.pub`. Manage later changes inside the guest. |
| `run --setup` or `environment apply` | Use `create --user-data FILE` for a first-boot Bash script and explicitly switch accounts for user-level steps. Manage existing guests and Linux with your deployment tools. |
| `doctor --guest` or guest metrics in `top` and `stats` | Run diagnostics and collect guest measurements inside the guest. `spook doctor` and `spook stats` report host-side information. |
| `stop --ssh` or `restart --ssh` | Request native shutdown or restart. If the guest asks for confirmation, complete it inside the guest and check state before retrying. |

## Choose a success signal

**A setup script finished.** Follow the [first-boot example](../../README.md#first-boot). Have the script report its outcome to CI. Inside the guest, read `/private/var/db/com.spooktacular.user-data/exit-code` as root. Zero means the wrapper recorded success. A missing file can mean setup is pending or interrupted. Once the guest claims the job, it will not retry it automatically, even after interruption. Diagnose the failure and use a fresh clone for a clean retry.

**A runner can take a job.** Review the [script](../../examples/README.md), confirm installation succeeded, register the runner separately and wait for your CI provider to show it online. Keep registration secrets out of templates.

**An operator can sign in.** Use a new name and an existing key pair. The signed writer needs host administrator authorization. Supply the guest password at first boot.

```sh
spook create worker --user builder --offline-keys --ssh-key ~/.ssh/id_ed25519.pub
spook run worker
spook ip worker
```

Verify the guest’s host key independently and configure your own client’s trust records before automating access. A previous `spook-` alias may not match the IP. Once Remote Login is ready, test a noninteractive login from the host.

```sh
address=$(spook ip worker) &&
  ssh -o BatchMode=yes -o StrictHostKeyChecking=yes -o ConnectTimeout=10 \
    -i ~/.ssh/id_ed25519 "builder@$address" id -un
```

Look for `builder` and exit status zero. If the fingerprint changes, investigate the guest identity before reconnecting. Isolate clones of prepared templates until you rotate inherited host keys and credentials. Prefer cloning [before first boot](../../README.md#workflows).

[Check a signed build on EC2 Mac](../Testing/EC2Retest.md) · [Troubleshoot first boot](../../SUPPORT.md) · [Look up a command](../Reference/GeneratedCommands.md)
