## Spooktacular 0.4.2 for Apple Silicon

- The signed installer verifies the app, CLI and service resource before restoring the service. This moves the deep signature check out of Homebrew 7 postflight. If Homebrew lost track of 0.4.1, follow the [retry guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.4.2/docs/homebrew.md#retry-an-interrupted-installation).
- `spook doctor` reports the primary IPv4 interface and MTU. The advisory leaves the host settings and exit status unchanged.
- The updated GitHub Runner, GitLab Runner and OpenClaw recipes test HTTPS inside the guest before downloading software. Download the new JSON files to use these checks.

[EC2 Mac retest checklist](https://github.com/Spooky-Labs/spooktacular/blob/v0.4.2/docs/ec2-retest.md)

### Install on a clean Mac

Follow the [Homebrew and package guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.4.2/docs/homebrew.md) for the Spooky Labs tap. For a direct install, download the `.pkg` and its `.pkg.sha256` file into an empty directory. Run the following there and finish the installation in Installer.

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

[Quick start](https://github.com/Spooky-Labs/spooktacular#quick-start) · [Manual](https://github.com/Spooky-Labs/spooktacular/blob/v0.4.2/docs/spook.1) · [Changes since v0.4.1](https://github.com/Spooky-Labs/spooktacular/compare/v0.4.1...v0.4.2)
