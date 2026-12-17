## Spooktacular 0.4.4 for Apple Silicon

- The tagged build adds GitHub attestations for the final ZIP, installer and three downloadable environment recipes.
- [Validate a recipe in your editor](https://github.com/Spooky-Labs/spooktacular/blob/v0.4.4/Environments/README.md#validate-in-an-editor) without changing its JSON.
- [Watch the dashboard](https://spooktacular.io/#dashboard) with sample VMs and explore the [agent documentation index](https://spooktacular.io/llms.txt).

### Verify a CI-built download

Use the current GitHub CLI from the directory containing the downloaded file. Substitute the ZIP or recipe filename to check another artifact. To verify the downloaded provenance bundle, add `--bundle Spooktacular-0.4.4.sigstore.json` to the command.

```sh
gh attestation verify Spooktacular-0.4.4-macos-arm64.pkg --repo Spooky-Labs/spooktacular \
  --signer-workflow Spooky-Labs/spooktacular/.github/workflows/release.yml --source-ref refs/tags/v0.4.4
```

[EC2 Mac retest checklist](https://github.com/Spooky-Labs/spooktacular/blob/v0.4.4/docs/ec2-retest.md)

### Install on a clean Mac

Follow the [Homebrew and package guide](https://github.com/Spooky-Labs/spooktacular/blob/v0.4.4/docs/homebrew.md) for the Spooky Labs tap. For a direct install, download the `.pkg` and its `.pkg.sha256` file into an empty directory. Run the following there and finish the installation in Installer.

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

[Quick start](https://github.com/Spooky-Labs/spooktacular#quick-start) · [Manual](https://github.com/Spooky-Labs/spooktacular/blob/v0.4.4/docs/spook.1) · [Changes since v0.4.3](https://github.com/Spooky-Labs/spooktacular/compare/v0.4.3...v0.4.4)
