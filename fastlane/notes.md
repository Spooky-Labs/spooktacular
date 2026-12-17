## Spooktacular 0.4.0 for Apple Silicon

Install GitHub Actions Runner, GitLab Runner or OpenClaw with [guest recipes](https://github.com/Spooky-Labs/spooktacular/blob/v0.4.0/Environments/README.md). Download the JSON files and environments.sha256 below or verify a signed OCI artifact. Configure your own accounts after installation.

- New macOS guests use ASIF sparse disks. Existing RAW guests remain supported.
- Inspect a stopped guest's boot chain with `spook disk inspect dev`.
- Attach persistent data disks and read-only installation directories on each boot.

### Install on a clean Mac

Follow the [Homebrew and package guide](https://github.com/Spooky-Labs/spooktacular/blob/main/docs/homebrew.md) for the Spooky Labs tap. For a direct install, download the `.pkg` and its `.pkg.sha256` file into an empty directory. Run the following there and finish the installation in Installer.

```sh
shasum -a 256 -c Spooktacular-*.pkg.sha256 && open Spooktacular-*.pkg
```

After a direct package installation, register the account that will manage the guests.

```sh
sudo /bin/bash /Applications/Spooktacular.app/Contents/Resources/service-control configure "$USER"
spook service status
man spook
```

**Existing ZIP installations** have no automatic migration path. Keep your current installation in place and back up stopped guests before changing installation methods. The package refuses to overwrite a manual installation.

[Quick start](https://github.com/Spooky-Labs/spooktacular#quick-start) · [Manual](https://github.com/Spooky-Labs/spooktacular/blob/main/docs/spook.1) · [Changes since v0.3.0](https://github.com/Spooky-Labs/spooktacular/compare/v0.3.0...v0.4.0)
