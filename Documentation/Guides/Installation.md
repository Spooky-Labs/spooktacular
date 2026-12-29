# Installation

Homebrew and direct downloads use the same signed and notarized macOS package. Choose one installation method, then verify the host before creating your first VM.

Use an Apple Silicon Mac running macOS 27 or later. You need administrator access and disk space for Apple’s restore image, the installed guest and future writes. For an SSH-only install on EC2 Mac, see [Deploy on AWS EC2 Mac](AWS.md).

Spooktacular uses an existing macOS user to manage VMs. You don’t need to sign up or create a new user. Homebrew sets up the local service automatically. If you download the package yourself, verify it first and run the one-time setup command after installation.

If you installed from a standalone ZIP, leave it in place and back up stopped VMs. Review the [migration guide](Migration.md#switch-to-the-package-installer) before changing installation methods.

The package includes `spook`, `spookd` and the optional `spook connect` command. For multiple Macs, [run Server](Server.md) on Linux and [download Desktop](Desktop.md) separately. The Desktop demo also works on its own.

## Homebrew

Open Terminal as the Mac user who will manage the VMs. Run `brew` as that user. Homebrew calls `sudo` to install the signed package and configure the system service. Keep `sudo` off the `brew` command.

When Homebrew prints `Running installer for spooktacular` and Terminal prompts for `Password:`, enter your Mac login password and press Return. Terminal hides the characters as you type. You’ll choose a separate guest password when you first start a VM.

```shell
brew install --cask spooky-labs/tap/spooktacular
```

Wait for Homebrew to report a successful installation. The [Spooky Labs tap](https://github.com/Spooky-Labs/homebrew-tap) configures `spookd` to run as the installing user on first install. Run `spook` without `sudo`. Upgrades preserve the original operator and service account.

If you want to authenticate before Homebrew downloads the package, run `sudo -v` in the same Terminal window first. [Homebrew’s sudo guide](https://docs.brew.sh/Installation#running-without-sudo) explains which steps require administrator privileges.

The full name `spooky-labs/tap/spooktacular` [trusts only this cask](https://docs.brew.sh/Tap-Trust). You can review the [cask definition](https://github.com/Spooky-Labs/homebrew-tap/blob/main/Casks/spooktacular.rb) before installing. Warnings about other taps don’t require changes for Spooktacular.

## Download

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

You can repeat setup with the same accounts. Omitting the service account keeps the saved one. Starting in 0.8.1, specifying a different operator or service account stops setup and reports the saved pair. Keep the original accounts and VM library in place. Changing ownership requires a separate migration.

## Verify the host

After either installation method, run these commands as the registered operator.

```shell
spook --version
spook service status
spook doctor
```

Compare the client and service versions. Look for `spookd` online and confirm that both the Virtualization and vmnet entitlement checks pass. If a check fails, follow the suggested remedy and run `spook doctor` again.

## Repair a version mismatch

Installers starting with 0.8.1 check the receipt, app version and app build before unloading the service. Older installers lack that protection. Running one over a newer installation can leave an older CLI alongside a newer app, even if Installer reports failure.

Pause automation. Before starting any guests, compare the receipt and installed app with the CLI and service versions above.

```shell
pkgutil --pkg-info com.spooktacular.app.pkg
plutil -extract CFBundleShortVersionString raw /Applications/Spooktacular.app/Contents/Info.plist
plutil -extract CFBundleVersion raw /Applications/Spooktacular.app/Contents/Info.plist
```

If the host is idle and all guests are stopped, back up the library. Follow the [direct package steps](#download) to reinstall the newest of those releases or a later build. Keep the receipt and saved accounts. Skip first-time configuration. [Verify the host](#verify-the-host) again and compare `spook ps -a` with your original inventory before resuming automation. If you cannot confirm the host is idle, or the repair fails, [request help](../../SUPPORT.md) before making further changes.

## If Homebrew says it’s already installed

An interrupted password prompt can leave a cask entry before macOS installs the package. If `brew` reports the latest version but `spook` is missing, compare the two records.

```shell
brew list --cask --versions spooktacular
pkgutil --pkg-info com.spooktacular.app.pkg
ls -ld /Applications/Spooktacular.app /usr/local/bin/spook
```

If Homebrew lists a version but the receipt, app and CLI are all missing, follow the [interrupted installation guide](../Reference/Homebrew.md#retry-an-interrupted-installation). If the app is present and signature verification fails, stop and investigate before running any helper. Preserve the VM library and operator record.

## Start your first VM

Run `spook ps -a` to check which names are available. An empty list is normal on a new host. Follow [Run your first Mac](GettingStarted.md) to install macOS in a new VM, boot it and sign in over SSH.

For setup without SSH, see [Connect from CI or an EC2 Mac](GuestAccess.md) before creating the VM. The installed CLI requests separate sudo authorization when it writes a first-boot script or offline public keys. For unattended use, check the operator’s permissions as described in [Deploy on AWS EC2 Mac](AWS.md).

## Upgrade an existing installation

Review the [migration guide](Migration.md) before upgrading scripts that use built-in guest commands. Save any files you need from ephemeral VMs. Stopping one deletes it. Resume paused guests, shut down all guests and confirm their state with `spook ps -a`. Wait for downloads, installations and other operations to finish. See [Stop and restart a guest safely](Lifecycle.md) if a guest takes time to shut down.

If the **installed** CLI and service are already 0.8.2 or later, run this read-only check as the original operator.

```shell
spook doctor --upgrade --json
```

Look for `Upgrade readiness`. A failed check exits 3. Read the `remedy` for the guest names or pending work. A running VM is healthy during ordinary `spook doctor` checks, but it blocks an upgrade. The preview leaves the service running. Keep new jobs paused until Installer finishes its own check under the maintenance lock.

If Installer only says the installation failed, check `spook service status` and review the entries around the time of the attempt. This command shows recent package messages locally.

```shell
sudo grep -F 'Spooktacular:' /var/log/install.log | tail -20
```

Resolve the reported cause before retrying. If versions disagree, [repair the installation](#repair-a-version-mismatch). Keep raw logs private.

For a Homebrew installation, run the upgrade as the original operator.

```shell
brew upgrade --cask spooktacular
```

For a direct package installation, download, verify and install the new package. Upgrades keep the original VM permissions and service user. Run `spook --version`, `spook service status` and `spook doctor` to check the updated host.
