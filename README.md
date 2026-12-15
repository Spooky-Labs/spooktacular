# Spooktacular

Spooky Labs' command-line VM manager for Apple silicon Macs running macOS 27 or later.

## Install

Download a notarized ZIP from GitHub Releases and compare its SHA-256 digest with the accompanying checksum. Extract the archive, open its Spooktacular directory in Terminal and run the following commands.

```sh
sudo ./install.sh "$PWD" "$USER"
spook info
spook service status
```

The installer sets up a system LaunchDaemon under your non-root account. To use a separate existing service account, pass its name as the final argument. The installer handles first installations only.

## Run macOS

```sh
spook create dev
spook run dev --wait
spook ps
spook network list
spook ssh dev
spook exec dev -- sw_vers
spook stop dev --ssh
```

The first boot prompts for a guest password. The default account is `developer`. The SSH shutdown option runs the guest's shutdown command with sudo. Guest networks use separate NAT subnets. Verify route compatibility and enforce access rules before running untrusted guests.

## Build and release

Use Xcode 27 on Apple silicon, Ruby 3.3 and Bundler. Run `bundle install` and `bundle exec fastlane mac build` to build the CLI and archive the daemon without distribution credentials.

For local signing, set the version in `Shared/Protocol.swift`, commit and push the reviewed code, then run `bundle exec fastlane mac release`. Check the ZIP, then run `bash fastlane/stage.sh` with GitHub CLI authenticated. This stages the two assets and pushes an annotated tag containing the ZIP digest. Actions checks the digest, installer, signatures, app version and notarization ticket before publishing the draft.

For hosted signing, push a version tag such as `v0.1.0` on a reviewed commit to publish a GitHub release automatically. The workflow checks the tag format, sets the CLI and app versions, exports both binaries with Developer ID signing, verifies their identities and the daemon's entitlements, then notarizes and staples the app. GitHub publishes the ZIP and checksum only after validation succeeds.

The signing job needs the team App Store Connect API credentials in `APPLE_API_KEY_ID`, `APPLE_API_ISSUER_ID` and `APPLE_API_KEY_P8` (PEM or base64). The key must be authorized for cloud-managed Developer ID signing, provisioning and notarization. Restrict version tag creation to trusted maintainers.

Run the Spooktacular workflow manually on main to rehearse signing and notarization. A manual run saves a short-lived artifact and does not publish a release.

With an authorized account signed in to Xcode, run `bundle exec fastlane mac release` locally to submit to Apple and create a verified ZIP in `build/release`. The local lane does not publish to GitHub.
