# Security policy

[Report a vulnerability privately](https://github.com/Spooky-Labs/spooktacular/security/advisories/new) to the Spooky Labs maintainers. Keep sensitive reports out of public issues, discussions and pull requests.

## Supported versions and scope

We target security fixes at the [latest stable release](https://github.com/Spooky-Labs/spooktacular/releases/latest). Please report issues in older versions and development branches too. Include the version or commit so we can check which releases are affected. We do not promise backports.

Reports about the CLI, daemon, installer, guest provisioning, network access, recipes and release integrity are welcome. Include host and guest versions, required access, steps using a disposable guest, and the impact you observed. Remove passwords, tokens, keys, machine identifiers, network details and personal data. Avoid attaching VM disks or restore images.

## Coordinated vulnerability disclosure

1. We aim to acknowledge a private report within three business days and share an initial assessment within seven business days. We may ask for a smaller reproduction or a sanitized log in the private thread.
2. We prioritize critical issues immediately. We aim to provide an update at least every two weeks while a confirmed issue is open and to fix confirmed medium and higher severity vulnerabilities within 60 days of the report. These timelines are targets. If a fix takes longer, we will explain the delay and share available mitigations.
3. We coordinate disclosure with the reporter. We publish affected versions, impact, mitigations and the fixed version in a [GitHub security advisory](https://github.com/Spooky-Labs/spooktacular/security/advisories) and link it in the release notes. We ask before crediting a reporter publicly. Active exploitation may require an earlier warning.

## Verify a download

For CI builds starting with v0.4.4, download the artifact and its matching `.sigstore.json` bundle from the same [release](https://github.com/Spooky-Labs/spooktacular/releases). Run the following with a current GitHub CLI, substituting the version and filename you downloaded. The same bundle covers the ZIP, the installer when provided, and the three recipe files.

```sh
version=0.4.4
gh attestation verify "Spooktacular-$version-macos-arm64.pkg" \
  --bundle "Spooktacular-$version.sigstore.json" \
  --repo Spooky-Labs/spooktacular \
  --signer-workflow Spooky-Labs/spooktacular/.github/workflows/release.yml \
  --source-ref "refs/tags/v$version"
```

If verification fails, stop and report the discrepancy privately. A locally staged build is labeled in the release notes and has no CI build attestation. Check the [installer signature and checksum](docs/homebrew.md#install-the-package-directly) before installation. GitHub release immutability applies to releases published after v0.4.4.

## Operating a VM

- Use a non-root operator account. Review recipe commands, including inherited steps, before running them.
- Treat guest images, setup scripts and existing SSH keys as trusted inputs. Confirm the guest identity before sending credentials.
- Separate NAT subnets can still allow traffic through host routes. Check host, VPN and firewall rules before running untrusted code.
