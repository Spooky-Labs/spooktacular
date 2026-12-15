# Security policy

[Report a vulnerability privately](https://github.com/Spooky-Labs/spooktacular/security/advisories/new) to the Spooky Labs maintainers. Keep sensitive reports out of public issues, discussions and pull requests.

Include the affected release or commit, host and guest versions, required access, steps using a disposable guest, and the impact you observed. Remove passwords, tokens, keys, machine identifiers, network details and personal data. Avoid attaching VM disks or restore images.

## Scope

Reports about the CLI, daemon, installer, guest provisioning, network access and release integrity are welcome. Identify whether you used the latest release or a development checkout.

## Operating a VM

- Verify the release checksum before running the installer. Use a non-root operator account.
- Treat guest images, setup scripts and existing SSH keys as trusted inputs. Confirm the guest identity before sending credentials.
- Separate NAT subnets can still allow traffic through host routes. Check host, VPN and firewall rules before running untrusted code.
