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

## Unattended setup (development version)

Create a VM and provide the first password through a pipe from a secret manager. In this example the password is already in the login Keychain.

```sh
spook create builder --user builder --full-name "CI Builder" --ssh-key ~/.ssh/id_ed25519.pub
security find-generic-password -s spook-builder -w | spook run builder --password-stdin --wait --timeout 1800 --setup bootstrap.sh
```

Passwords stay out of command arguments and the daemon's JSON records. Remote Login defaults to on and graphical auto-login defaults to off. Use `--auto-login` only on trusted guests. With `--no-remote-login`, SSH setup and waiting are unavailable. A headless machine without Remote Login needs another access method.

Repeat `--ssh-key FILE` to authorize multiple public keys. This step uses the host's OpenSSH and Expect tools after macOS provisions the first user. It trusts the first SSH host key for the VM's unique alias, so use it only on a trusted network. A changed host key fails verification. Have a matching private key available to OpenSSH or ssh-agent. After a timeout, use `spook wait builder --timeout 1800` to check TCP 22 and pipe the same password to `spook provision builder --password-stdin` to retry key installation.

Use `--setup FILE` on a run or restart for an explicit SSH command under the guest user. The CLI streams the script to /bin/sh -se and waits for its exit. A failure leaves the guest running. Retry a reviewed, idempotent script with `spook exec builder -- /bin/sh -se < bootstrap.sh`. A script runs only when requested. See [the roadmap](ROADMAP.md) for recurring guest launchd jobs and shared directories.

To add another standard account on a running Mac, pipe two lines to `spook account add builder --user tester --password-stdin`. The first line supplies the guest administrator password for sudo and the second supplies the new password. This requires a trusted SSH host key and working public-key login. Provisioning prompts currently assume English macOS. Verify account access inside the guest before relying on it in CI.

## Templates and snapshots (development version)

On an APFS storage volume, capture a stopped VM either before first boot for fresh accounts, or after shutdown for a prepared environment.

```sh
spook template create clean --from base
spook template list
spook create job --from clean --ephemeral
spook template rm clean --yes
```

Each child receives a private writable ASIF overlay and APFS clones of the frozen layers and platform files. Children can outlive their template. The stack limit is eight overlays. A prepared template inherits existing accounts and every secret on the disk, including SSH server keys. Sanitize it before sharing. Fresh first-boot templates are preferable for independent identities.

An ephemeral guest is removed with its snapshots on normal shutdown or explicit power-off. A failed guest may require manual cleanup. For a persistent VM, omit `--ephemeral`. Use a stopped, persistent VM for rollback.

```sh
spook snapshot create builder clean
spook snapshot list builder
spook snapshot restore builder clean --yes
spook snapshot rm builder clean --yes
```

Restore replaces the current disk, configuration and platform files. Snapshots exclude RAM and external data. Removing a VM deletes its snapshots.

## Test

From the repository root, run `swift test` on macOS 27 with Xcode 27 selected. For the same run with coverage, use `bundle exec fastlane mac test`. SwiftPM writes coverage to `.build/debug/codecov/Spooktacular.json`. Open Package.swift in Xcode for individual Swift Testing cases. Keep using the Xcode project to sign and archive the two products.

The CLI suite checks arguments, output, requests and guest operations. The daemon suite sends requests and image file handles over anonymous XPC to the real service and manager in a private temporary directory. The tests use APFS and DiskImageKit, simulate the hypervisor and SSH prompts, and never start the installed launchd job, provision real accounts or download an IPSW. Use a signed Apple silicon host separately for live VM boot, vmnet and production code-signing acceptance tests.

## Build and release

Use Xcode 27 on Apple silicon, Ruby 3.3 and Bundler. Run `bundle install` followed by `bundle exec fastlane mac build`. Pull requests and pushes to main run this lane without signing secrets.

| Fastlane lane | Purpose |
| --- | --- |
| `mac test` | Run Swift Testing with code coverage. |
| `mac bootstrap_match` | Initialize signing locally as the Apple Account Holder. |
| `mac signing` | Read the Developer ID Application certificate, key and profile from private encrypted Match storage. |
| `mac verify_signing` | Export both products with Match and validate Developer ID signatures and entitlements without notarizing or publishing. |
| `mac release` | Build, export, verify, notarize, staple and package locally under build/release. |
| `mac verify` | Check an existing ZIP, checksum, installer, Developer ID team and identifiers, entitlements, version, ticket and Gatekeeper assessment. |
| `mac stage` | Stage the verified ZIP and checksum on GitHub and push one annotated version tag from a clean, reviewed main branch. |
| `mac publish_staged` | Have Actions verify the draft against the commit and tag digest before publishing. |

[Match](https://docs.fastlane.tools/actions/match/) defaults to read-only access to the private Spooky-Labs/spooktacular-certificates repository on master. For initial setup only, set FASTLANE_USER to the Apple Account Holder email, then run `bundle exec fastlane mac bootstrap_match` locally. Use the regular Apple login and two-factor prompts. Match stores the Developer ID Application signing identity and macOS profile for com.spooktacular.app encrypted in that repository. The verify_signing workflow input checks read-only retrieval separately from releasing. Set MATCH_PASSWORD and provide Git access. GitHub Actions uses MATCH_GIT_BASIC_AUTHORIZATION and a temporary signing keychain. Use SPOOK_SIGNING=xcode for automatic signing with an authorized Xcode account instead.

[Fastlane notarize](https://docs.fastlane.tools/actions/notarize/) requires either FL_NOTARIZE_KEYCHAIN_PROFILE naming a stored notarytool profile or APPLE_API_ISSUER_ID, APPLE_API_KEY_ID and APPLE_API_KEY_P8 (PEM or base64). An Xcode login alone cannot authenticate this action.

Rehearse the hosted release with workflow_dispatch on main. A plain vX.Y.Z tag builds and publishes on GitHub. For a locally signed package, set the version in Shared/Protocol.swift before building, push the reviewed source, then use `bundle exec fastlane mac stage` with authenticated GitHub CLI or GH_TOKEN. Protect main and version tag creation. Keep the signing and publication permissions separate.
