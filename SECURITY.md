# 🔒 Security policy

[Report a vulnerability privately](https://github.com/Spooky-Labs/spooktacular/security/advisories/new) to the Spooky Labs maintainers. Keep sensitive reports out of public issues, discussions and pull requests.

## Supported versions and scope

We target security fixes at the [latest stable release](https://github.com/Spooky-Labs/spooktacular/releases/latest). Please report issues in older versions and development branches too. Include the version or commit so we can check which releases are affected. We do not promise backports.

Reports about the CLI, daemon, installer, guest provisioning, network access, user data and release integrity are welcome. Include host and guest versions, required access, steps using a disposable guest, and the impact you observed. Remove passwords, tokens, keys, machine identifiers, network details and personal data. Avoid attaching VM disks or restore images.

## Coordinated vulnerability disclosure

1. We aim to acknowledge a private report within three business days and share an initial assessment within seven business days. We may ask for a smaller reproduction or a sanitized log in the private thread.
2. We prioritize critical issues immediately. We aim to provide an update at least every two weeks while a confirmed issue is open and to fix confirmed medium and higher severity vulnerabilities within 60 days of the report. These timelines are targets. If a fix takes longer, we will explain the delay and share available mitigations.
3. We coordinate disclosure with the reporter. We publish affected versions, impact, mitigations and the fixed version in a [GitHub security advisory](https://github.com/Spooky-Labs/spooktacular/security/advisories) and link it in the release notes. We ask before crediting a reporter publicly. Active exploitation may require an earlier warning.

## Trust boundaries

![](.github/art/security.svg)

These boundaries describe v0.11.0. For deployments using v0.7.0, review its [release-specific guidance](https://github.com/Spooky-Labs/spooktacular/blob/v0.7.0/SECURITY.md) before changing guest access. [Plan the migration](Documentation/Guides/Migration.md).

| Boundary | Protection | What the operator must check |
| --- | --- | --- |
| Host to service | [XPC](Sources/Daemon/XPCService.swift) checks the operator and CLI signature. The [client](Sources/CLI/XPCClient.swift) checks the service signature. | Protect the operator account and host administrator access. The daemon is unprivileged and uses the configured service account’s file access. |
| Host to stopped disk | The [signed writer](Sources/CLI/Guest/UserData.swift) checks the mounted device and writes fixed guest paths under sudo. | Review the script as guest root code. Keep private keys and credentials out of the image. Verify the server independently before first login. |
| Guest networking | Shared NAT is the default. Private groups trust the Mac and peer VMs. Restricted mode filters IPv4 traffic. | Review allowed addresses and ports. Protect any service you expose with authentication. Keep suspended memory as private as the VM disk. |
| Host to guest | Operators choose and configure their own clients. Spooktacular opens no guest SSH sessions. | Verify the guest fingerprint through an independent trusted channel. Rotate host keys on copies of provisioned guests. A snapshot can restore old credentials. |
| [OCI registry](Documentation/Guides/Registry.md) | Imports verify image digests. A digest alone cannot authenticate a publisher. | Share approved digests through a trusted channel. Limit access to registry credentials, guest disks and cached chunks. Publish only images you are allowed to distribute. |
| Desktop to server | The optional Desktop listener authenticates each device. A viewer sees inventory across that server. Operator authority covers every connected Mac. | Keep the listener private. Issue a distinct token per device. Limit shared inventory and revoke compromised tokens on the server. Treat launch scripts as code execution in the guest. See [Desktop access](Documentation/Guides/Server.md#enable-desktop-access). |
| Enrolled Mac to server | The operator opts in to an outbound mutual TLS connection. Local profiles limit what the server can start. | Protect the enrollment directory and server. Approve only trusted job scripts and isolate disposable guests. Drain before disconnecting and revoke the certificate pin when retiring a Mac. |
| Runner setup | The [example scripts](examples/README.md) switch to the guest user before downloading software and verify SHA-256 before installation. | Review the script and checksum source. Keep registration tokens and personal credentials out of the script. |
| Build to operator | Apple signatures identify the publisher. CI provenance binds the downloads to the release workflow. | Verify the version, signer, commit and bytes. A valid signature cannot guarantee correct behavior. |

The [test suite](https://github.com/Spooky-Labs/spooktacular/tree/main/Tests) exercises parsing and simulated operations. [EC2 retest instructions](Documentation/Testing/EC2Retest.md) cover live behavior. Neither replaces independent review of privileged installer changes or isolation on your host.

## Maintainer response and recovery

- Check private reports, dependency alerts and secret alerts. For a suspected exposure, restrict access, revoke or rotate the affected credential at its issuer, review usage and replace dependent secrets before closing the incident. Never test a discovered value or paste it into a ticket. Record evidence for false positives privately.
- If a release is suspect, pause publication and tap updates, preserve logs, check the tag and provenance, and warn affected users. Publish a corrected version and advisory. Do not move the old tag or overwrite downloads.
- For loss of maintainer access, an authorized organization owner should restore least-privilege access, review GitHub rules and Actions, and verify control of Apple signing, Match, the tap and DNS. Test recovery with a second authorized person and record the date, elapsed time and unresolved dependencies privately. A written procedure alone does not demonstrate continuity.

## Verify a download

For CI releases starting with [v0.4.4](https://github.com/Spooky-Labs/spooktacular/releases/tag/v0.4.4), use a current [GitHub CLI](https://cli.github.com/manual/gh_attestation_verify). Download the package and matching `.sigstore.json` bundle from [one release](https://github.com/Spooky-Labs/spooktacular/releases/latest) into an empty directory. Compare the version on the bundle with the release tag. The commands below derive the package name from that bundle.

No GitHub login or token is required. The public tag lookup and initial trust data download need network access.

```sh
version=$(printf '%s\n' Spooktacular-*.sigstore.json |
  sed -nE 's/^Spooktacular-([0-9]+\.[0-9]+\.[0-9]+)\.sigstore\.json$/\1/p')
test -n "$version" &&
commit=$(curl -fsSL -H 'Accept: application/vnd.github.sha' \
  "https://api.github.com/repos/Spooky-Labs/spooktacular/commits/v$version") &&
gh attestation verify "Spooktacular-$version-macos-arm64.pkg" \
  --bundle "Spooktacular-$version.sigstore.json" \
  --repo Spooky-Labs/spooktacular \
  --signer-workflow Spooky-Labs/spooktacular/.github/workflows/release.yml \
  --source-ref "refs/tags/v$version" --source-digest "${commit:?Missing tag commit}"
```

For a signed-in automated check, run the [verified download script](.github/scripts/download-verified-release.sh) from an empty directory using its absolute path. It resolves the latest stable tag once or accepts a specific tag and an optional trusted commit SHA. It verifies the package provenance and checksum without installing anything.

If you already have an independently trusted full commit SHA, set `commit` to that SHA instead of looking up the tag. Stop if either command fails.

If verification fails, stop and report the discrepancy privately. A locally staged build is labeled in the release notes and has no CI build attestation. Check the [installer signature and checksum](Documentation/Reference/Homebrew.md#install-the-package-directly) before installation. GitHub release immutability applies to releases published after v0.4.4.

## Operating a VM

- Use a non-root operator account. Review user data before staging it. It runs as guest root.
- Treat guest images, setup scripts and existing SSH keys as trusted inputs. Confirm the guest identity before sending credentials.
- Separate NAT subnets can still allow traffic through host routes. Check host, VPN and firewall rules before running untrusted code.
