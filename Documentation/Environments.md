# Build and run a guest environment

Install GitHub Actions Runner in a macOS VM named `build`. The host prepares the recipe. The guest downloads and installs the software. Register the runner separately.

For a fresh macOS install, the host stages the recipe on disk with sudo. The guest runs the steps as the initial guest user. For a trusted script that requires guest root, use `create --user-data` instead. See [Connect from CI or an EC2 Mac](GuestAccess.md).

Only apply recipes you trust. Installers can modify the guest and read its credentials. Restrict self-hosted runners to trusted workloads.

## Build the recipe on the host

For a downloaded release recipe, verify its checksum, skip the build step and substitute its filename for `runner.json` in the remaining commands. For a source checkout, start at the repository root and combine the macOS base recipe with the GitHub runner steps. `runner.json` contains the instructions. You can inspect it before any command runs in the guest.

```sh
spook environment build Environments/github-runner.json --output runner.json
spook environment inspect runner.json
```

## Install on a fresh VM

Choose an unused name. Approve the host writer and set the guest administrator password at first boot. To stage an optional public key, add `--offline-keys --ssh-key ~/.ssh/id_ed25519.pub`. For a self-contained job, add `--no-remote-login` instead.

```sh
spook environment run runner.json --name build
```

## Verify the installation

Startup returns before the install and checks finish. Inside the guest, read `sudo cat /private/var/db/com.spooktacular.user-data/exit-code`. Zero means all steps completed successfully. A missing result can mean the job is still running or was interrupted.

Use your own deployment tools for existing VMs and Linux. You can still build, inspect, sign and verify their recipes.

The bundled recipes check each download endpoint with HTTPS HEAD. They allow four attempts for transient failures with delays of 1, 2 and 4 seconds. A certificate error or a forbidden request stops the preflight. The retry loop runs before installation. Review the guest state before repeating an interrupted install.

## Connect the runner to GitHub

For the complete workflow and recipe sources, see the [environment examples](../Environments/README.md).

The guest checks HTTPS, verifies the archive’s SHA-256 checksum and checks the installed runner version. A successful check leaves the VM running. It does not install Xcode, register a runner or start a job.

If you disabled Remote Login, arrange runner registration in your guest automation. Otherwise, verify the host key and connect with your own client, for example `ssh "developer@$(spook ip build)"`. Substitute your chosen guest username. In the guest, change to `~/actions-runner`. Follow [GitHub’s registration and startup instructions](https://docs.github.com/en/actions/how-tos/manage-runners/self-hosted-runners/add-runners) from the configuration step. Check that the runner is online in GitHub before dispatching a trusted workflow. Keep registration tokens out of recipes and templates.

For a single job, review [GitHub’s just-in-time runners](https://docs.github.com/en/actions/reference/security/secure-use#using-just-in-time-runners). VM cleanup and runner deregistration are separate operations.

## Keep data across VM resets

For a persistent `build` VM, finish any jobs, record the guest’s `diskutil list` output, shut it down as described in [Stop and restart a guest safely](Lifecycle.md) and check for `stopped` with `spook ps -a`. Stopping an ephemeral guest deletes it. Run these commands on the host with an unused volume name.

```sh
spook volume create workspace --size 16G
spook run build --volume workspace
spook volume list
```

In the guest, identify the new disk by comparing `diskutil list` before and after attachment. Format only a verified blank disk, once. Include `--volume workspace` on each `spook run` that needs it. VM snapshots never capture an independent data volume. Make separate backups before changing guest software.
