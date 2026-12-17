# Build and apply a guest environment

Turn a fresh Mac into a build runner. Keep the installation steps in Git and supply credentials when you register the runner.

## Overview

A recipe selects a guest operating system. The host resolves local parent files, then streams installation steps and checks into the guest over authenticated SSH. Each step runs in a separate shell. See <doc:Commands> for the full command reference.

    spook environment build Environments/github-runner.json --output runner.json
    spook environment inspect runner.json
    spook environment run runner.json --name build --ssh-key ~/.ssh/id_ed25519.pub

Use a fresh guest for the example recipes. Register runners or onboard an agent separately after installation. Only apply trusted files. Installers can modify the guest and read its credentials.

### Keep data across VM resets

    spook volume create workspace --size 16G
    spook run build --volume workspace
    spook volume list

Identify and format the new blank disk in the guest. Attach it on each boot. VM snapshots never capture an independent data volume. Make separate backups before changing guest software.
