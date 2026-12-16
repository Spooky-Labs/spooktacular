## Spooktacular for Apple Silicon

Run macOS VMs in the background on macOS 27 or later. This release adds a signed and notarized macOS installer alongside the ZIP.

- Automate first boot with passwords on standard input, SSH public keys and a setup script.
- Create disposable guests from templates and restore stopped guests from snapshots.
- See VM states in color, use plain JSON in scripts and read the full command reference with `man spook`.

### Install on a clean Mac

Follow the [Homebrew and package guide](https://github.com/Spooky-Labs/spooktacular/blob/main/docs/homebrew.md) for the Spooky Labs tap. For a direct install, download the `.pkg` and its `.pkg.sha256` file into an empty directory. Run the following there and finish the installation in Installer.

```sh
shasum -a 256 -c Spooktacular-*.pkg.sha256 && open Spooktacular-*.pkg
```

After a direct package installation, register the account that will manage the guests.

```sh
sudo /Library/PrivilegedHelperTools/com.spooktacular.app.service configure "$USER"
spook service status
man spook
```

**Existing ZIP installations** have no automatic migration path. Keep your current installation in place and back up stopped guests before changing installation methods. The package refuses to overwrite a manual installation.

[Quick start](https://github.com/Spooky-Labs/spooktacular#quick-start) · [Manual](https://github.com/Spooky-Labs/spooktacular/blob/main/docs/spook.1) · [Changes since v0.1.0](https://github.com/Spooky-Labs/spooktacular/compare/v0.1.0...v0.2.0)
