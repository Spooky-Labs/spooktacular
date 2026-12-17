# Installation

Install Spooktacular with Homebrew or the signed macOS package, then verify the host before creating your first VM.

## Overview

Use an Apple Silicon Mac running macOS 27 or later. You need administrator access and disk space for Apple’s restore image, the installed guest and future writes. On an EC2 Mac, connect to the host over SSH first.

Spooktacular uses an existing macOS user to manage VMs. You don’t need to sign up or create a new user. Homebrew sets up the local service automatically. If you download the package yourself, verify it first and run the one-time setup command after installation.

> Important: The package installer can’t migrate a standalone ZIP installation. Leave it in place and back up stopped VMs before changing installation methods.

### Homebrew

Run this command as the user who will manage the VMs.

```shell
brew install --cask spooky-labs/tap/spooktacular
```

The [Spooky Labs tap](https://github.com/Spooky-Labs/homebrew-tap) installs the signed, notarized package. On first install, it gives your current Mac user permission to manage VMs and runs the background service as that user. You can complete the installation over SSH without a graphical login.

### Download

Download the macOS `.pkg` and its matching `.pkg.sha256` file from [GitHub Releases](https://github.com/Spooky-Labs/spooktacular/releases/latest) into an empty folder. In Terminal, change to that folder and check both files.

```shell
shasum -a 256 -c Spooktacular-*.pkg.sha256 && pkgutil --check-signature Spooktacular-*.pkg
```

Proceed only if the checksum passes and the package has a trusted Developer ID Installer signature with team ID `4AM5US9G8B`. Open the package in Installer and complete the installation.

On first install only, open Terminal as the Mac user who will manage the VMs. Run this command to give that user access and start the background service. The installer runs as root and can’t determine which user should control the VMs.

```shell
sudo /bin/bash /Applications/Spooktacular.app/Contents/Resources/service-control configure "$USER"
```

By default, the service runs under the operator’s account. To run it under a separate local account, append that existing account’s name to the configuration command during initial setup. Both accounts must be non-root users.

### Verify the host

After either installation method, run these commands as the registered operator.

```shell
spook service status
spook doctor
```

Look for `spookd` online and confirm that both the Virtualization and vmnet entitlement checks pass. If a check fails, follow the suggested remedy and run `spook doctor` again.

### Start your first VM

Run `spook ps -a` to check which names are available. An empty list is normal on a new host. Follow <doc:GettingStarted> to install macOS in a new VM, boot it and sign in over SSH.

### Upgrade an existing installation

Before upgrading, save any files you need from ephemeral VMs. Stopping one deletes it. Resume paused guests, shut down all guests and confirm their state with `spook ps -a`. Wait for downloads, installations and other operations to finish. See <doc:Lifecycle> if a guest takes time to shut down.

For a Homebrew installation, run the upgrade as the original operator.

```shell
brew upgrade --cask spooktacular
```

For a direct package installation, download, verify and install the new package. Upgrades keep the original VM permissions and service user. Run `spook --version`, `spook service status` and `spook doctor` to check the updated host.

If an installation was interrupted, follow the [recovery instructions](https://github.com/Spooky-Labs/spooktacular/blob/main/docs/homebrew.md#retry-an-interrupted-installation).
