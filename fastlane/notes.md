## Spooktacular 0.3.0 for Apple Silicon

- Monitor running guests with `spook top`, watch inventory changes with `spook ps --watch` and stream lifecycle events with `spook events`.
- Wait for an SSH greeting with `--wait`. Add a public key to an existing guest with `spook provision dev --ssh-key ~/.ssh/id_ed25519.pub` on a trusted network.
- Use the signed app’s bundled service script for package installation and removal. Homebrew also installs shell completions.
- Explore the [DocC guides and tutorial](https://github.com/Spooky-Labs/spooktacular/tree/v0.3.0/Documentation).

A macOS guest can ignore a native shutdown request. Use `spook stop dev --ssh` with Remote Login enabled and be prepared to enter the guest’s sudo password.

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

[Quick start](https://github.com/Spooky-Labs/spooktacular#quick-start) · [Manual](https://github.com/Spooky-Labs/spooktacular/blob/main/docs/spook.1) · [Changes since v0.2.0](https://github.com/Spooky-Labs/spooktacular/compare/v0.2.0...v0.3.0)
