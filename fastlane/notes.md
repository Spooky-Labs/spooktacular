## Spooktacular 0.4.3 for Apple Silicon

- The CLI, daemon and SwiftPM tests now use Swift 6. The compiler checks the service and reply closure across the XPC handoff.
- `spook doctor` still reports the primary IPv4 interface and MTU. Jumbo frames alone no longer trigger a warning. Guest HTTPS worked at both 9001 and 1500 in the EC2 Mac retest.
- The GitHub Runner, GitLab Runner and OpenClaw recipes identify the endpoint when guest HTTPS fails. Download the updated JSON files to get the new troubleshooting guidance.

[EC2 Mac retest checklist](https://github.com/Spooky-Labs/spooktacular/blob/v0.4.3/docs/ec2-retest.md)

### Install on a clean Mac

Follow the [Homebrew and package guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.4.3/docs/homebrew.md) for the Spooky Labs tap. For a direct install, download the `.pkg` and its `.pkg.sha256` file into an empty directory. Run the following there and finish the installation in Installer.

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

[Quick start](https://github.com/Spooky-Labs/spooktacular#quick-start) · [Manual](https://github.com/Spooky-Labs/spooktacular/blob/v0.4.3/docs/spook.1) · [Changes since v0.4.2](https://github.com/Spooky-Labs/spooktacular/compare/v0.4.2...v0.4.3)
