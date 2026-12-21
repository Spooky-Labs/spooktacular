# 📦 Install and upgrade Spooktacular

![](../.github/art/review.svg)

[![Tap checks](https://github.com/Spooky-Labs/homebrew-tap/actions/workflows/tap.yml/badge.svg?branch=main)](https://github.com/Spooky-Labs/homebrew-tap/actions/workflows/tap.yml)

The [Spooky Labs tap](https://github.com/Spooky-Labs/homebrew-tap) distributes a signed and notarized installer for Apple Silicon Macs running macOS 27 or later. Administrator access is required. Existing ZIP installations, including v0.1.0, cannot migrate automatically.

## Install with Homebrew

Run Homebrew as the Mac user who will manage the guests. When Homebrew announces the installer and asks for `Password:`, enter that user’s Mac login password in Terminal. No characters appear as you type. To authenticate before staging the package, run `sudo -v` first. Keep `brew` and `spook` unprivileged.

```sh
brew install --cask spooky-labs/tap/spooktacular
spook service status
man spook
```

Homebrew uses [sudo for the package and system service](https://docs.brew.sh/Installation#running-without-sudo). On first install the cask runs `spookd` under the installing user’s account. Upgrades keep the original operator and service account. For passwordless setup on AWS-provided macOS images, see [Deploy on AWS EC2 Mac](https://spooktacular.io/docs/documentation/spooktacular/aws/).

Creating a VM with `--user-data` or `--offline-keys` can prompt again. This authorizes the signed writer to place root-owned files on the stopped guest disk. Run `spook` as the registered operator. For automation, test noninteractive authorization and disk access before starting a job. The guest password you set at first boot is separate. In the [development workflow](migration.md), `environment run` also stages files using this writer.

### Shell completion

Homebrew installs Zsh and Bash completions. To avoid writing into a restricted system Fish directory, generate Fish completion in your own configuration after each install or upgrade. Run these commands in Fish.

```fish
mkdir -p "$__fish_config_dir/completions"
spook --generate-completion-script fish > "$__fish_config_dir/completions/spook.fish"
```

### Retry an interrupted installation

**Homebrew lists the latest version, but the app and command are missing.** Homebrew [saves the cask definition before running the installer](https://github.com/Homebrew/brew/blob/bd35fb4f8fc91c4eecb9210aa74f875b81eca22a/Library/Homebrew/cask/installer.rb#L156-L209). A canceled or expired password prompt can leave that definition behind. The v0.5.0 uninstall hook checks the app’s signature, so `brew reinstall` can also fail when the app is missing. `brew install --force` still checks the installed version.

Wait for Homebrew and Installer to exit. Check the Mac from the account that started the installation.

```sh
brew list --cask --versions spooktacular
pkgutil --pkg-info com.spooktacular.app.pkg
ls -ld /Applications/Spooktacular.app /usr/local/bin/spook \
  /Library/LaunchDaemons/com.spooktacular.app.daemon.plist
launchctl print system/com.spooktacular.app.daemon
find "$(brew --caskroom spooktacular)" -type f
```

If the receipt, app, CLI and service are all absent and only a package and cask definition remain, Homebrew has staged the download without completing installation. A second `brew install` may report that you already have the latest version. [Report the interrupted install](https://github.com/Spooky-Labs/homebrew-tap/issues) with the results above and `brew --version`. Redact personal paths. Leave the cask directory, VM library and operator record in place.

If the installed app fails signature verification, stop before running any helper. Follow the [security reporting instructions](../SECURITY.md). Warnings about unrelated taps are separate from installer failures. The [fully qualified cask name](https://docs.brew.sh/Tap-Trust) grants trust only to Spooktacular.

**Homebrew 7 reported a failed 0.4.1 postflight.** The package may already be installed even if the cask is missing. Version 0.4.2 verifies the app, CLI and service resource inside the signed installer before restoring the service. Shut down all guests and wait for pending work. Use the original operator account.

```sh
brew update
brew list --cask --versions spooktacular
```

If listed, run `brew upgrade --cask spooktacular`. If absent, run `brew install --cask spooky-labs/tap/spooktacular`. Check `brew list --cask --versions spooktacular`, `spook --version` and `spook service status` together. Keep receipts, the operator record and VM data in place. Stop and investigate any further signature errors.

**Interrupted package installation.** Retry the same package installer on an idle host. The installer checks for its recovery marker or the exact v0.2.0 helper and manual, verifies signed products and checks for an existing service. It moves a recognized obsolete helper into a root-only recovery directory under `/private/var/db`. It refuses ambiguous files and unmanaged storage. Preserve the library and operator record if you need to request help.

## Install the package directly

Download the `.pkg` and matching `.pkg.sha256` from [GitHub Releases](https://github.com/Spooky-Labs/spooktacular/releases/latest) into an empty folder. For CI builds from v0.4.4 onward, also download the `.sigstore.json` bundle and [verify provenance without a GitHub login](../SECURITY.md#verify-a-download). In that folder, verify the checksum and look for the Developer ID Installer signature with team ID `4AM5US9G8B`.

```sh
shasum -a 256 -c Spooktacular-*.pkg.sha256 && pkgutil --check-signature Spooktacular-*.pkg
```

After verification, open the package in Installer. On first install only, run the setup command as the existing Mac user who will manage the guests. This starts the local service and limits VM management to that user. Homebrew handles this step automatically.

```sh
sudo /bin/bash /Applications/Spooktacular.app/Contents/Resources/service-control configure "$USER"
spook service status
man spook
```

To run the service under a separate existing local account, append that account name to the first configuration command. The service runs without a graphical login. The CLI and daemon still verify each other's signatures.

## Standalone ZIP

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

## Upgrades, removal and VM data

- Check `spook ps -a` and shut down running guests. Resume paused VMs before shutting them down. Wait for image downloads, installations and other operations to finish.
- During maintenance the daemon refuses new mutations. The service helper requires confirmation that the daemon is idle before unloading it. If it cannot verify the running service, it stops the operation.
- The installer refuses to take over an existing manual ZIP installation. Automatic migration from v0.1.0 is not supported. Back up stopped VMs before changing installation methods.
- Homebrew removes the launchd job and receipt-owned software. Reinstalling reads the original operator record. Both `/Library/Application Support/Spooktacular` and `/Library/Application Support/Spooktacular Operator` remain outside the receipt. No Homebrew cleanup step erases VM data.
- To intentionally delete a guest and its snapshots, use `spook rm NAME` and confirm the name before uninstalling. Remove templates separately. Treat any remaining backups, templates and disks as sensitive data.

After shutdown, use `brew upgrade --cask spooktacular` to update a Homebrew installation or `brew uninstall --cask spooktacular` to remove it.

## Maintainer checklist

Both signing identities are already provisioned in Match. For routine builds and new runners, use read-only signing. The verification lane signs a temporary installer, checks its signature and inspects its contents without submitting to Apple. Release builds additionally use the App Store Connect key for notarization. Neither workflow needs a personal Apple password or a saved Apple login session.

For package builds, Fastlane imports the two Match identities into a fresh, randomly protected build keychain. It selects that keychain explicitly for `productbuild` and removes it when the lane finishes, including on failure. The login keychain stays the default. If a build cannot retrieve an identity, check repository access and the Match passphrase before considering a new certificate.

1. Give the runner read access to Match using `MATCH_GIT_BASIC_AUTHORIZATION` and `MATCH_PASSWORD`. Keep both in the application repository's Actions secrets. Never put Apple credentials or signing assets in the public tap.
2. Run `SPOOK_PACKAGE=1 bundle exec fastlane mac verify_signing`. Set the repository Actions variable `SPOOK_PACKAGE` to `1` after the installer identity is available in Match. This keeps the existing ZIP-only release path available until then. An enabled package build must pass all checks. It never silently falls back to a ZIP.
3. Run `bundle exec fastlane mac build` for an unsigned package rehearsal. It tests a temporary service installation with simulated system commands and inspects an expanded package. It never installs a service. For a signed rehearsal set `SPOOK_PACKAGE=1` and run the release and verify lanes with a saved `FL_NOTARIZE_KEYCHAIN_PROFILE` or the `APPLE_API_ISSUER_ID`, `APPLE_API_KEY_ID` and `APPLE_API_KEY_P8` secrets. Use the same setting for the stage lane and the hosted workflow.
4. On a disposable Apple silicon Mac with macOS 27 or later, verify a signed install, shutdown refusal with an active guest, upgrade, reinstall and removal. Check both local and SSH-only operator selection, the manual, signed XPC access and survival of a stopped guest. Treat this as separate from the unsigned build checks.
5. Publish a new stable version from reviewed main. The installer and ZIP each have a versioned filename and checksum. The three recipe filenames are stable and share `environments.sha256`. A staged release pins the hashes of both products in its annotated tag. Existing release assets must stay immutable.

## Certificate provisioning

Reserve `bundle exec fastlane mac bootstrap_installer` for initial provisioning when no installer identity exists in Match. It requires the Apple Account Holder and a local `FASTLANE_USER`. Do not use this lane to set up another Mac or to verify an existing identity.

The local bootstrap requests the current [Developer ID Installer G2 certificate](https://developer.apple.com/help/account/certificates/replace-developer-id-certificates/) for the same team as the application. Fastlane 2.243.0 needs a local compatibility adapter for this step. It runs only in the installer bootstrap and its offline test. Read-only Match sync and CI signing use the stock gem. Recheck [Fastlane's G2 support](https://github.com/fastlane/fastlane/pull/29677) when updating the lockfile.

## Tap automation

The tap's [Homebrew workflow](https://github.com/Spooky-Labs/homebrew-tap/actions/workflows/tap.yml) checks public releases every six hours or on manual dispatch. The updater validates the download URL, GitHub asset digest, attached checksum, installer identity, notarization, receipt, CLI, daemon, service helper and manual. It refuses downgrades and changed digests for a published version. It publishes the cask and the tap README together. After each update or manual run, a fresh macOS 27 runner installs the public cask, checks signed XPC access and entitlements, locates the manual, and tests removal and reinstallation with a file in the VM library. This check does not boot a guest.

For immediate updates, install a GitHub App on only `Spooky-Labs/homebrew-tap` with Actions write access. Set the upstream repository variable `TAP_APP_ID` and secret `TAP_APP_PRIVATE_KEY`. The publish workflow requests a short-lived installation token and dispatches the same validation job. The scheduled path needs no cross-repository credentials.
