# Homebrew distribution

[![Tap checks](https://github.com/Spooky-Labs/homebrew-tap/actions/workflows/tap.yml/badge.svg?branch=main)](https://github.com/Spooky-Labs/homebrew-tap/actions/workflows/tap.yml)

The [Spooky Labs tap](https://github.com/Spooky-Labs/homebrew-tap) publishes installation instructions when a verified installer is available. The v0.1.0 release uses the standalone ZIP installer. Keep using the [published installation guide](https://github.com/Spooky-Labs/spooktacular#-install) until the tap lists Spooktacular.

## Installing a package

Use Homebrew from the account that will manage the guests. On first install the cask registers the non-root user who invokes sudo, including in an SSH session. The service runs under that user. Existing package installations retain their operator and service account across updates.

For a direct installation of a signed package, verify the matching checksum and the Developer ID Installer signature, then open the package. After a first installation, explicitly register your user.

```sh
sudo /Library/PrivilegedHelperTools/com.spooktacular.app.service configure "$USER"
spook service status
man spook
```

To run the service under a separate existing local account, append that account name to the first configuration command. The service runs without a graphical login. The CLI and daemon still verify each other's signatures.

## Upgrades, removal and VM data

- Check `spook ps -a` and shut down running guests. Resume paused VMs before shutting them down. Wait for image downloads, installations and other operations to finish.
- During maintenance the daemon refuses new mutations. The service helper requires confirmation that the daemon is idle before unloading it. If it cannot verify the running service, it stops the operation.
- The installer refuses to take over an existing manual ZIP installation. Automatic migration from v0.1.0 is not supported. Back up stopped VMs before changing installation methods.
- Homebrew removes the launchd job and receipt-owned software. Reinstalling reads the original operator record. Both `/Library/Application Support/Spooktacular` and `/Library/Application Support/Spooktacular Operator` remain outside the receipt. No Homebrew cleanup step erases VM data.
- To intentionally delete a guest and its snapshots, use `spook rm NAME` and confirm the name before uninstalling. Remove templates separately. Treat any remaining backups, templates and disks as sensitive data.

## Maintainer checklist

1. With the correct Apple Account Holder signed in, set `FASTLANE_USER` locally and run `bundle exec fastlane mac bootstrap_installer` once. Match stores the Developer ID Installer identity in the private encrypted certificate repository. Never put Apple credentials or signing assets in the public tap.
2. Run `SPOOK_PACKAGE=1 bundle exec fastlane mac verify_signing`. Set the repository Actions variable `SPOOK_PACKAGE` to `1` after the installer identity is available in Match. This keeps the existing ZIP-only release path available until then. An enabled package build must pass all checks. It never silently falls back to a ZIP.
3. Run `bundle exec fastlane mac build` for an unsigned package rehearsal. It tests a temporary service installation with simulated system commands and inspects an expanded package. It never installs a service. For a signed rehearsal set `SPOOK_PACKAGE=1` and run the release and verify lanes with the notarization credentials described in the [README](../README.md). Use the same setting for the stage lane and the hosted workflow.
4. On a disposable Apple silicon Mac with macOS 27 or later, verify a signed install, shutdown refusal with an active guest, upgrade, reinstall and removal. Check both local and SSH-only operator selection, the manual, signed XPC access and survival of a stopped guest. Treat this as separate from the unsigned build checks.
5. Publish a new stable version from reviewed main. Each release asset uses a versioned filename and a separate SHA-256 file. A staged release pins the hashes of both products in its annotated tag. Existing release assets must stay immutable.

## Tap automation

The tap's [Homebrew workflow](https://github.com/Spooky-Labs/homebrew-tap/actions/workflows/tap.yml) checks public releases every six hours or on manual dispatch. The updater validates the download URL, GitHub asset digest, attached checksum, installer identity, notarization, receipt, CLI, daemon, service helper and manual. It refuses downgrades and changed digests for a published version. It publishes the cask and the tap README together.

For immediate updates, install a GitHub App on only `Spooky-Labs/homebrew-tap` with Actions write access. Set the upstream repository variable `TAP_APP_ID` and secret `TAP_APP_PRIVATE_KEY`. The publish workflow requests a short-lived installation token and dispatches the same validation job. The scheduled path needs no cross-repository credentials.
