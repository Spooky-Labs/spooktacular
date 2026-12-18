# Build and apply a guest environment

Install GitHub Actions Runner in a macOS VM named `build`. The host prepares the recipe. The guest downloads and installs the software.

## Overview

### Build the recipe on the host

From the repository root, combine the macOS base recipe with the GitHub runner steps. `runner.json` contains the instructions. You can inspect it before any command runs in the guest.

    spook environment build Environments/github-runner.json --output runner.json
    spook environment inspect runner.json

### Install on a fresh VM

Choose an unused VM name and an existing SSH public key. `environment run` creates the VM and sends the recipe steps over SSH. Each step runs in a separate shell.

    spook environment run runner.json --name build --ssh-key ~/.ssh/id_ed25519.pub

### Install on an existing VM

If `build` is already running, has SSH access and has no runner installed, you can use `apply` instead.

    spook environment apply build runner.json

Both commands verify the download’s SHA-256 checksum and check the installed runner version. Register the runner with GitHub separately before sending it jobs. Keep registration tokens out of the recipe.

> Important: Only apply recipes you trust. Installers can modify the guest and read its credentials.

### Keep data across VM resets

    spook volume create workspace --size 16G
    spook run build --volume workspace
    spook volume list

Identify and format the new blank disk in the guest. Attach it on each boot. VM snapshots never capture an independent data volume. Make separate backups before changing guest software.
