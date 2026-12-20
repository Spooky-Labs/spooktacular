# Spooktacular 0.5.7 retest on EC2 Mac

For per-VM storage, follow the [two-volume EC2 Mac test](ec2-storage.md).

Testing the separate Spooktacular Server preview? Follow the [Server testing guide](https://spooktacular.io/docs/documentation/spooktacular/servertesting/). The release checks below use the public CLI.

Run on an idle Apple Silicon host with macOS 27 or later. Use a trusted network, the registered operator account, fresh VM names and an existing Ed25519 login key available to OpenSSH. Skip any step that would overwrite an existing guest. Never send passwords, keys, identifiers or unredacted logs with the report.

## Verify the download

Follow the [signed-out verification instructions](../SECURITY.md#verify-a-download) with a fresh GitHub CLI configuration and no tokens. Check the installer, ZIP and all three recipe files against the same bundle. Verify that a modified copy of a recipe and a mismatched source tag both fail. Keep the originals unchanged.

## Install and check

Record `brew --version` and the existing inventory. Stop all guests and let pending operations finish. Run `brew update` and `brew list --cask --versions spooktacular`. Upgrade a listed older cask with `brew upgrade --cask spooktacular`. For a clean install or an [untracked 0.4.1 package](homebrew.md#retry-an-interrupted-installation), run `brew install --cask spooky-labs/tap/spooktacular`. Record which path you tested. Use separate disposable hosts for other installation cases.

```sh
brew list --cask --versions spooktacular
codesign --verify --strict --deep /Applications/Spooktacular.app
spook --version
spook service status
spook doctor
spook ps -a
spook template list
```

Expect the cask, client and service to report 0.5.7. Confirm the install returned zero and existing guests and templates are still listed. Confirm the host checks pass. Test [Fish completion](homebrew.md#shell-completion) as the operator. On a separate disposable host with a failed 0.2.0 package installation, follow the [retry guide](homebrew.md#retry-an-interrupted-installation). Preserve existing VM data. On macOS 26, test only the extracted standalone CLI. Expect a macOS 27 requirement and exit code 1.

## Dedicated storage checks

On disposable mounts, verify that `spook doctor --storage /Volumes/SpookA --json` reports a failed read and exits 3 for a missing private folder. Verify the check creates nothing. Prepare the folder using the two-volume guide and repeat. A readable folder passes the storage check. A move preview also requires the folder to be empty. While a storage check is pending, confirm that `spook service status` and `spook ps -a` respond in another session.

After create, move and reattach, compare the guest's active IPv4 address with `spook ip NAME`. The saved MAC and reserved address should survive move and reattachment. On an SSH timeout, distinguish a different lease from a slow SSH service. Keep host key verification enabled.

## EC2 networking

Run `spook doctor --json` on the host. Record the `interface`, `mtu` and any `advisory` under `Host IPv4 MTU`. This reads the primary IPv4 interface. Routes through VPNs or additional interfaces may differ. At MTU 9001, confirm that the value appears without an advisory. An unavailable MTU still produces an advisory and leaves the exit code unchanged.

The v0.4.2 EC2 retest found HTTP 200 from a guest at both host MTU 9001 and 1500 after a clean reboot. The tester also reported a VPC routing change. The cause of the original failure is unresolved. The v0.4.2 advisory can appear on a working host.

Once a running guest has trusted SSH access, test a destination the workload needs. Substitute the guest name and URL as appropriate.

```sh
spook exec qa-mac --no-input -- curl -q -fsSIL --proto '=https' --max-time 25 -o /dev/null -w '%{http_code}\n' https://github.com/
```

A successful HEAD request confirms that endpoint answered at the time of the test. If it fails, check the actual recipe URL and whether the server or proxy accepts HEAD. For internet traffic through a public NAT gateway, [AWS recommends an instance MTU of 1500 or less](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-basics.html). Apple's [vmnet MTU setting](https://developer.apple.com/documentation/vmnet/vmnet_network_configuration_set_mtu(_:_:)) applies to the VM network. Its default is already 1500. It cannot configure the EC2 uplink.

Keep the existing host settings for the first check. If downloads fail, confirm guest DNS, outbound TCP 443, NAT routing, TLS trust and [path MTU discovery](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/network_mtu.html). Ask the host operator to review any interface changes with a recovery path available. A remote network change can interrupt SSH. Spooktacular never changes the host MTU.

## First boot, remote execution and shutdown

The examples use an existing macOS Keychain item named `spook-retest` that the operator can read noninteractively. Replace the function body with your secret provider as needed. Disable shell tracing. Use the same guest password throughout this disposable test.

```sh
guest_secret() { security find-generic-password -s spook-retest -w; }
spook create qa-mac
spook template create qa-clean --from qa-mac
guest_secret | spook run qa-mac --ssh-key ~/.ssh/id_ed25519.pub --password-stdin --wait
spook exec qa-mac --no-input -- sw_vers
spook exec qa-mac --no-input -- curl -q -fsSIL --proto '=https' --max-time 25 -o /dev/null -w '%{http_code}\n' https://github.com/
spook exec qa-mac --shell 'echo ready && id -un'
spook exec qa-mac -- printf '%s\n' 'a b'
spook exec qa-mac -- ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
guest_secret | spook restart qa-mac --ssh --password-stdin --wait --no-input
guest_secret | spook stop qa-mac --ssh --password-stdin --no-input
spook ps -a
```

Expect the guest OS version, HTTP 200, two lines of shell output and the literal text `a b`. Keep the fingerprint locally for comparison. The restart and shutdown should finish without a prompt. Check that the service reports `stopped` before proceeding. Plain `spook stop` still depends on guest cooperation.

## Verify offline public keys

Use a disposable, unbooted macOS template or a fresh restore. Confirm the registered operator can authorize the signed writer. For the negative check use an unrelated temporary key. Never use a production identity for this test.

```shell
spook create qa-key --user builder --ssh-key ~/.ssh/id_ed25519.pub --offline-keys
spook run qa-key
```

Set the guest password. Startup should return without installing keys over SSH. Once Remote Login starts, connect with `spook ssh qa-key`, verify the fingerprint independently and confirm `id -un` returns `builder`. In the guest compare the fingerprint from `ssh-keygen -lf /etc/ssh/spooktacular/authorized_keys/builder` with the intended public key. Check that no copy appeared in the home file.

1. Authenticate with only the matching key, then only the unrelated key. Disable password fallback and agent identities for both attempts. Keep host key checks on. Only the matching key should work.
2. Shut down cleanly, start again and repeat the successful login. A stopped VM with offline keys must refuse template capture.
3. In the guest remove the offline authorization as an administrator. Keep an existing session open and confirm a new login with that key fails. Restore a separate home-file authorization and verify it still works.
4. Repeat creation with `--no-remote-login` or a booted template. Each must fail without publishing another VM. On a new disposable guest combine offline keys with the script below, leaving Remote Login enabled. Verify the key still works after the script cleans up.

## Stage a guest script without SSH

Use a matching signed package whose `spook create --help` lists `--user-data`. Use an unused name and a fresh restore. Check that the registered operator can authorize the installed writer without a prompt for the headless test. Prepare this trusted file as `probe.sh` on the host.

```bash
set -eu
umask 077
/usr/bin/id -u >> /private/var/db/spook-probe-runs
```

Run the following as the operator. Use the same protected password source as above.

```sh
spook create qa-script --user-data ./probe.sh --no-remote-login --no-input
guest_secret | spook run qa-script --password-stdin --no-input
```

Inspect the guest through an independent console or inspect its Data volume read-only **after** a clean shutdown. A VM start alone does not prove success. In the guest, `/private/var/db/spook-probe-runs` should contain one line with `0`, and `/private/var/db/com.spooktacular.user-data/exit-code` should contain `0`. Both `/Library/spooktacular-user-data.sh` and `/Library/LaunchDaemons/com.spooktacular.user-data.plist` should be gone. Repeat a cold boot without supplying a new password. The file should still contain one line. If you cannot observe the guest, report this check as unverified.

Repeat with a fresh unbooted template and append `exit 42` to the probe. Check for one invocation, status 42 and an unchanged template. Try a prepared template and an empty file separately. Both should fail without publishing a VM. On a separate host where the operator lacks noninteractive authorization, creation with `--no-input` should fail without a prompt or a registered VM. Check for leftover mounts with `diskutil list` before retrying.

## Check unattended SSH and guest HTTPS

Before stopping the disposable guest in the first-boot test, run these as the registered operator. Alternatively, start it again with `spook run qa-mac --wait`.

```sh
spook doctor --guest qa-mac --json
spook wait qa-mac --https github.com --timeout 120
```

Check that the CLI and service are from the same build. Expect separate successful SSH greeting and batch login checks, then an HTTPS response. The second probe checks the root path and accepts 2xx or 3xx. Test the recipe’s full endpoints separately.

For comparison, run these commands independently in the same job, even if a readiness check fails. Use a guest whose SSH host key you have already verified. Capture each exit code and the HTTP status separately.

```sh
spook exec qa-mac --no-input --timeout 15 -- true
spook exec qa-mac --no-input --timeout 25 -- curl -q --head --silent --output /dev/null --proto '=https' --max-time 15 --connect-timeout 8 --write-out '%{http_code}\n' https://github.com/
```

The first command tests authenticated OpenSSH access. The second tests a single HTTPS request inside the guest. Expect exit 0 for both and a 2xx or 3xx HTTP status. A successful curl exit alone can include HTTP errors. Record the result for each stage even when another fails.

Starting in v0.5.3, plain `spook wait qa-mac` asks the daemon for the greeting. Doctor checks the greeting through the daemon and tests the operator’s login independently for the same running VM. The HTTPS command uses verified OpenSSH directly. In v0.5.2 both commands require a successful greeting from the CLI before attempting login.

1. Repeat all four commands from the actual automation job. Let it start the checks after the initiating SSH session closes. Save the exit codes and stage names in a private job log. After a planned reboot, restart the guest and repeat with no interactive login. If the workload requires a console session, record that dependency.
2. In an isolated job without the guest login key or SSH agent, confirm that the greeting can pass while batch login fails and doctor exits 3. Restore the original job context. Keep strict host verification on.
3. In v0.5.3 an explicit Local Network denial to the service fails the greeting. Since v0.5.4, repeat plain `wait` and `doctor --guest` in each session. If only the service is denied, expect a real greeting from the CLI and a doctor advisory. If both are denied, expect an immediate failure naming both processes. Check that doctor still reports batch login separately. Recheck `run --wait`, `restart --wait` and prepared-clone key rotation in the lifecycle tests. Inspect VM state after a failed wait before retrying a start. OpenSSH failures may have different diagnostics. Record an unobserved denial as untested. A closed port, wrong lease or a missing greeting must never be labelled a privacy denial on its own.
4. In a disposable guest, exercise a temporary DNS or outbound HTTPS interruption during recipe preflight. Restore access before the last attempt. Check that setup runs once and the checksum is verified. Repeat with a persistent block and expect a bounded failure before the runner directory exists. Leave host networking and security policy untouched.

### Verify authenticated readiness

Use a disposable, persistent guest with Remote Login enabled, a verified host key and working batch credentials. Run each check independently. Record the OS build, CLI and service versions, session type, exit status and failing stage privately. Omit keys, passwords and tokens.

1. While the guest is running, run `spook wait qa-mac --authenticated --timeout 120`. Expect a verified login. Compare `spook wait qa-mac`, `spook doctor --guest qa-mac --json` and `spook exec qa-mac --no-input --timeout 15 -- true`. The authenticated check should work when a fresh verified login succeeds, even if the separate greeting is denied.
2. Repeat in a detached job after its initiating SSH connection closes. Repeat after a host reboot. For a stopped VM, use `spook run qa-mac --wait-authenticated --timeout 120`. For a running VM that can shut down normally, test `spook restart qa-mac --wait-authenticated --timeout 120`. Check `spook ps -a` after any failure before retrying.
3. With credentials withheld in an isolated job, expect login failure. With an untrusted key in an isolated SSH configuration, expect a trust failure. Neither case should prompt, enroll a key or run setup. Restore the normal job configuration. Never remove a production trust entry for this test.
4. During a pending authenticated wait on a disposable VM, stop the VM from another session. Expect failure even if it boots again at the same address. Verify that a new wait succeeds on the new boot. Check that `--wait` and `--wait-authenticated` together fail before starting or stopping a guest.

### Exercise unattended provisioning

Use matching CLI and service builds. Keep host privacy settings unchanged. Run the [template checks](#prepared-and-fresh-clones) twice with different disposable names, first over SSH and then in the job that stays running after that session closes. Use a trusted network. Make sure the job has access to its own secrets and SSH keys after logout.

For a prepared clone, start without `--wait`, then run `provision --rotate-host-keys`. For a fresh template, install a login key at first boot. In both cases, verify `spook wait NAME --authenticated --timeout 120` and a fresh `spook exec NAME --no-input -- true` before shutdown. Repeat with a disposable macOS environment recipe. Keep the template source fingerprint available for comparison. The rotated fingerprint must differ.

If both greeting readers report a Local Network denial, look for the OpenSSH availability message. The check must leave host trust unchanged until the actual install or rotation. Plain `wait` and the greeting part of `doctor --guest` should still report the denial. If the warning never appeared, mark this path untested. In a separate disposable account with no trusted template key, rotation must fail without recording a clone key. Never remove a real trust record to induce this case.

### Compare the service accounts

Use two clean, disposable hosts with the same OS build, console login state, network and signed package. Follow the [package installation guide](https://spooktacular.io/docs/documentation/spooktacular/installation/). On the first host use the normal operator as the service user. On the second, supply an existing dedicated non-root local account as the final argument at initial configuration. The operator stays the same. Substitute the approved account name for `_vmservice`.

```sh
sudo /bin/bash /Applications/Spooktacular.app/Contents/Resources/service-control configure "$USER" _vmservice
```

Use the default library and omit directory sharing, which requires matching accounts. Do not migrate existing data or change ownership. Confirm the service starts and the operator can boot a guest. If either fails, record that stage separately. Leave the Ethernet preference unchanged on both hosts.

Run the following checks independently as the operator in each context, including after a reboot. Use a running guest with verified key login. Keep the addresses and diagnostic output private.

```sh
spook ip qa-mac
route -n get "$(spook ip qa-mac)"
spook wait qa-mac --timeout 30
spook doctor --guest qa-mac --json
spook wait qa-mac --authenticated --timeout 30
```

Record which process read the greeting. An advisory crediting the CLI means the daemon was still denied. Compare the same job with the same credentials. A working login alone cannot establish that the service account changed privacy enforcement.

### Optional Ethernet policy comparison

This experiment tests the separate greeting check. It is optional and requires an administrator and a disposable, unmanaged Mac. Skip it if the host is shared, the policy is managed, or you cannot restore its exact prior state. [Apple TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy) documents the Ethernet setting. Whether it applies to the guest’s virtual route is an open question.

1. With two provisioned guests, confirm which IP belongs to each. Use `spook ip qa-mac` and `route -n get <guest-ip>` with the actual address. Record each route and baseline greeting, doctor and authenticated results in the failing job context. Before changing any preference, repeat after a normal reboot to control for the login session. If either guest lacks a reproducible denial, mark this comparison inconclusive.
2. Record whether `AllowedEthernetLocalNetworkAddresses` exists in the system `com.apple.network.local-network` defaults domain and preserve its complete array. Stop if you cannot distinguish an absent key from a read failure. Keep the second guest outside the exception as a control.
3. Only with explicit administrator approval, add the first guest’s IPv4 address as a single `/32` to that array, preserving existing entries. Use Apple’s system preference procedure with `sudo`. The example in TN3179 uses `-array`, which replaces the entire list. Use `-array-add` to append one entry to a verified array. This exempts **every program** from Local Network privacy checks for that address on applicable interfaces, across all ports, even if the address is reassigned. Leave Wi-Fi, SIP and the privacy database untouched.
4. Shut down both guests cleanly and restart the Mac. Confirm both guest addresses and routes are unchanged after starting them. Repeat the same checks for both guests in the same session conditions. A successful authenticated check alone says nothing about the Ethernet exception.
5. Even if the trial fails, restore the entire original array or remove only the trial key if it was absent. Shut down guests and restart the Mac again. Verify the setting and repeat both controls. Only a change confined to the selected guest that reverses on rollback supports this policy for that host. If neither guest changes, record no observed benefit. If the baseline does not return or both guests change, record the result as inconclusive.

## Cancel a disposable install

Use an unused name on an idle test host. Start `spook create qa-cancel`. During installation, run `spook install cancel qa-wrong` from another terminal and confirm the active operation continues. Run `spook install cancel qa-cancel`. Expect a cancellation acknowledgement, then a nonzero exit from the original create command. Confirm `spook ps -a` contains no partial VM, existing guests remain intact and a new installation with the same name can finish. Repeating cancel after completion must fail and preserve the VM.

For the space safeguard, use only an isolated test volume with a quota and sufficient room on the host. Check the preflight failure at 1 GiB free or less. If a safely bounded fixture is available, exercise the threshold during an install and check cleanup and retry. Never fill the host startup disk. Record untested cases.

## Prepared and fresh clones

Start with `qa-mac` stopped. Use a trusted network, source and siblings. Keep the source alias in `~/.ssh/known_hosts` and the matching login key available to OpenSSH.

- **Prepared template** — `qa-copy` inherits the account, authorized login keys and SSH server keys. Run `spook provision qa-copy --rotate-host-keys` before the first login under the clone’s alias. Omit `--ssh-key`. The CLI rejects combining it with `--rotate-host-keys`. Rotation uses the inherited login and the guest administrator password.
- **Fresh template** — `qa-clean` was captured before first boot. Supply `--ssh-key` when creating `qa-fresh` and set the guest password at first boot. Skip rotation.

```sh
spook template create qa-prepared --from qa-mac
spook create qa-copy --from qa-prepared --ephemeral
spook run qa-copy
guest_secret | spook provision qa-copy --rotate-host-keys --password-stdin --no-input
spook exec qa-copy --no-input -- ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
guest_secret | spook stop qa-copy --ssh --password-stdin
spook create qa-fresh --from qa-clean --ephemeral --ssh-key ~/.ssh/id_ed25519.pub
guest_secret | spook run qa-fresh --password-stdin --wait
spook exec qa-fresh --no-input -- ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
guest_secret | spook stop qa-fresh --ssh --password-stdin
spook ps -a
```

All three fingerprints should differ. Both ephemeral guests should disappear after shutdown. Stop on any unexpected identity change. Keep host-key verification enabled.

## Concurrent guest statistics

On a disposable host with two running test guests and trusted key login, record `spook ps -a --json`, then run `spook stats --guest --json`. Check names and order against the inventory and compare each guest’s counters with a single-guest run. Confirm no more than two simultaneous probe clients for this invocation. A stopped or paused guest keeps its row without a probe.

Run `spook stats --guest --watch --interval 1`. Interrupt during a sample and check for exit 130 and no remaining local probe processes. Repeat with one guest that lacks a trusted login. Expect a diagnostic on that row, a healthy reading for the other guest and no SSH prompt. Keep host-key checks enabled. Record sampling times and compare with v0.4.4 on the same host before drawing performance conclusions.

## Recipes and error handling

Download the two macOS runner JSON files and `environments.sha256` from [v0.5.7](https://github.com/Spooky-Labs/spooktacular/releases/tag/v0.5.7). Verify both checksums, then review the installation commands. Neither version check requires registration. OpenClaw needs a separate ARM64 Linux guest.

```sh
grep -E '  (github|gitlab)-runner.json$' environments.sha256 | shasum -a 256 -c -
spook environment inspect github-runner.json
spook environment inspect gitlab-runner.json
guest_secret | spook environment run github-runner.json --name qa-runner --ssh-key ~/.ssh/id_ed25519.pub --password-stdin --ephemeral
spook environment apply qa-runner gitlab-runner.json
guest_secret | spook stop qa-runner --ssh --password-stdin
```

Both installations should report successful checks. Repeat on a separate prepared clone with no runner installed, using `spook environment apply` for each recipe. Record fresh and prepared outcomes separately. On a separate disposable guest with blocked outbound HTTPS and working SSH, confirm that applying a runner recipe fails before creating the runner directory and names the endpoint and suggests checking the URL, DNS, TLS, outbound TCP 443 and proxy rules for HTTPS HEAD requests. Leave host routes and firewall rules alone. Confirm that `spook create qa-invalid --disk -5G --dry-run` exits with code 2 and identifies the invalid size. After confirming that `qa-absent` is absent, try `spook create qa-invalid --from qa-absent` and `spook template rm qa-absent --yes`. Both should suggest `spook template list`.

When finished, remove only the disposable resources you created. The persistent guest `qa-mac` and the templates `qa-clean` and `qa-prepared` remain until explicitly removed.
