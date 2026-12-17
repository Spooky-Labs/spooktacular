## Spooktacular 0.4.1 for Apple Silicon

- Supply a public key on first boot with `spook run dev --ssh-key ~/.ssh/id_ed25519.pub --wait`.
- On a trusted Mac clone, rotate inherited host keys with `spook provision job --rotate-host-keys`. Read the [requirements](https://github.com/Spooky-Labs/spooktacular/blob/v0.4.1/Documentation/SpookCore.docc/GuestAccess.md) first.
- Use `stop` or `restart` with `--ssh --password-stdin` for guest-authorized shutdown in CI. Native shutdown remains the default.
- Use `spook exec dev --shell 'sw_vers && id'` for shell syntax. Literal arguments after `--` keep their existing behavior.
- Recover recognized failed package installs and get clearer diagnostics for missing storage, unsupported hosts and invalid sizes.

[EC2 Mac retest checklist](https://github.com/Spooky-Labs/spooktacular/blob/v0.4.1/docs/ec2-retest.md)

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

[Quick start](https://github.com/Spooky-Labs/spooktacular#quick-start) · [Manual](https://github.com/Spooky-Labs/spooktacular/blob/main/docs/spook.1) · [Changes since v0.4.0](https://github.com/Spooky-Labs/spooktacular/compare/v0.4.0...v0.4.1)
