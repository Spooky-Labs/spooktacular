# 🧪 Test operator-managed guest access on EC2 Mac

This checklist covers **v0.11.1**, including [disk suspend](#test-disk-suspend-on-a-disposable-guest), [upgrade readiness](#check-upgrade-readiness) and [unattended recovery](#check-unattended-recovery). Testing an installed release? Start with its [release notes](https://github.com/Spooky-Labs/spooktacular/releases) and use the checklist at that tag. The [v0.5.7 checklist](https://github.com/Spooky-Labs/spooktacular/blob/v0.5.7/docs/ec2-retest.md) expects different SSH behavior.

![A script and public key are staged on a stopped guest disk before startup.](../Assets/first-boot.svg)

For per-VM storage, follow the [two-volume EC2 Mac test](EC2Storage.md).

Testing the separate Spooktacular Server preview? Follow the [Server testing guide](ServerTesting.md). The checks below exercise a single host without a server.

Run on an idle Apple Silicon host with macOS 27 or later. Use a trusted network, the registered operator account, and fresh VM names. Only the key tests need an existing Ed25519 login key pair. Skip any step that would overwrite an existing guest. Never send passwords, keys, identifiers or unredacted logs with the report.

## Verify the download

For a GitHub Actions release, follow the [signed-out verification instructions](../../SECURITY.md#verify-a-download) with a fresh GitHub CLI configuration and no tokens. Verify the installer against its bundle. Confirm that a modified copy of the installer and a mismatched source tag both fail. Keep the originals unchanged.

## Install and check

For an existing installation, record the inventory. Stop all guests and let pending operations finish. Use separate disposable hosts for different installation methods.

- **Signed candidate.** Record its source commit and verify the checksum and installer identity from the build. [Install the package directly](../Reference/Homebrew.md#install-the-package-directly). Installing from the tap would select the published build.
- **Published cask.** When testing a release through Homebrew, record `brew --version`, run `brew update` and check `brew list --cask --versions spooktacular`. [Install or upgrade](../Reference/Homebrew.md) as appropriate, then switch to that release’s checklist.

Run as the registered operator.

```sh
codesign --verify --strict --deep /Applications/Spooktacular.app
spook --version
spook service status
spook doctor
spook ps -a
spook template list
```

Confirm that the client and service match the test build. Confirm the install returned zero and existing guests and templates are still listed. Confirm the host checks pass. Test [Fish completion](../Reference/Homebrew.md#shell-completion) as the operator. On a separate disposable host with a failed 0.2.0 package installation, follow the [retry guide](../Reference/Homebrew.md#retry-an-interrupted-installation). Preserve existing VM data. On macOS 26, the package must refuse installation.

## Clean provisioning

Start with a disposable host that has never run Spooktacular. Check [root user data installation](../Guides/AWS.md#install-from-ec2-user-data) before a graphical login. Record whether the image already has a privacy policy or a console session. As the operator, check the empty inventory and boot a disposable guest in the default library first. Record any first-use prompts. Keep a separate result for a host that already has disk access.

## Existing installation

For each upgrade baseline (0.7.0, 0.8.0, 0.8.1, 0.8.2, 0.9.0 or 0.10.0), start on a separate clean host that has never had a newer version. Use the direct package and a dedicated service account. Confirm the receipt, app, CLI and running service [agree on the baseline](../Guides/Installation.md#repair-a-version-mismatch). A failed downgrade invalidates the baseline.

Record the first two values below and the VM inventory. Stop the guests and let pending work finish. Upgrade to 0.11.1, then run all three commands.

```sh
job=/Library/LaunchDaemons/com.spooktacular.app.daemon.plist
plutil -extract ProgramArguments.2 raw -o - "$job"
plutil -extract UserName raw -o - "$job"
plutil -extract AssociatedBundleIdentifiers.0 raw -o - "$job"
```

The first two values must stay unchanged. On 0.11.1 the final command must print `com.spooktacular.app`. Reboot and verify `spook service status` as the original operator before anyone signs in graphically.

Reinstall the same package on the idle host and repeat the checks. To test downgrade refusal, use the 0.10.0 installer only when a newer build is installed on a disposable host. Expect failure before service unload. Confirm the receipt, app, CLI, loaded job and VM inventory are unchanged. Skip this case if a newer build is unavailable. Do not use 0.7.0 or 0.8.0 as the incoming installer.

## Check upgrade readiness

Use an installed 0.11.1 CLI and service. Run `spook doctor --upgrade --json` as the operator and inspect the `Upgrade readiness` row. Also check that an ordinary `spook doctor` still passes on a healthy host while guests are active.

| State | What to verify |
| --- | --- |
| Idle with only stopped guests | The readiness row passes. The check leaves the service and inventory unchanged. |
| Running, then paused disposable guest | Each check exits 3 and names the guest and state. Resume it and request a clean shutdown. Wait for `spook ps -a` to show it stopped. |
| Image download or guest installation | Run the check in a second session while work is in progress. It must exit 3 and identify the pending operation. Repeat after completion. |
| Busy package reinstall | On a disposable host with a guest running, retry the same signed package. Expect refusal. Check [the installer log](../Guides/Installation.md#upgrade-an-existing-installation), verify the guest is still running and compare versions. After a clean shutdown, confirm the idle check and reinstall succeed. |

## Check unattended recovery

Follow [Verify unattended startup](../Guides/AWS.md#verify-unattended-startup) after a planned reboot with guests stopped. Capture the initial console state, service status, disk mapping and storage check from the unattended job before intervening. Keep a separate result for any retry after login or a manual mount. A pre-existing privacy grant tests persistence only.

Compare the saved guest identity, boot a disposable guest, verify its marker from inside the guest and shut it down cleanly. Record a missing volume, a directory denial and a guest boot failure separately. Never create a replacement directory to make a reboot test pass.

## Dedicated storage checks

On disposable mounts, verify that `spook doctor --storage /Volumes/SpookA --json` reports the mounted UUID, fails at the private folder and exits 3 for a missing directory. No read result should follow a failed prerequisite. Verify the check creates nothing. Prepare the folder using the two-volume guide and repeat. A readable folder passes the storage check. A move preview also requires the folder to be empty. While a storage check is pending, confirm that `spook service status` and `spook ps -a` respond in another session.

After create, move and reattach, compare the guest's active IPv4 address with `spook ip NAME`. The saved MAC and reserved address should survive move and reattachment. On an SSH timeout, distinguish a different lease from a slow SSH service. Keep host key verification enabled.

## EC2 networking

Run `spook doctor --json` on the host. Record the `interface`, `mtu` and any `advisory` under `Host IPv4 MTU`. This reads the primary IPv4 interface. Routes through VPNs or additional interfaces may differ. At MTU 9001, confirm that the value appears without an advisory. An unavailable MTU still produces an advisory and leaves the exit code unchanged.

Inside a running guest, test a destination the workload needs. Substitute the guest name and URL as appropriate.

```sh
curl -q -fsSIL --proto '=https' --max-time 25 -o /dev/null -w '%{http_code}\n' https://github.com/
```

A successful HEAD request confirms that endpoint answered at the time of the test. If it fails, check the actual download URL and whether the server or proxy accepts HEAD. For internet traffic through a public NAT gateway, [AWS recommends an instance MTU of 1500 or less](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-basics.html). Apple's [vmnet MTU setting](https://developer.apple.com/documentation/vmnet/vmnet_network_configuration_set_mtu(_:_:)) applies to the VM network. Its default is already 1500. It cannot configure the EC2 uplink.

Keep the existing host settings for the first check. If downloads fail, confirm guest DNS, outbound TCP 443, NAT routing, TLS trust and [path MTU discovery](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/network_mtu.html). Ask the host operator to review any interface changes with a recovery path available. A remote network change can interrupt SSH. Spooktacular never changes the host MTU.

## Test disk suspend on a disposable guest

**Disk suspend can terminate the VM and lose unsaved work.** Never run this test on a customer workload. Use an idle test Mac with the matching signed 0.11.1 CLI and system service. Record both OS builds, host model, service account type, login context, VM CPU and memory, disk layout and network mode. Keep names and identifiers private.

Use two disposable persistent macOS guests in the default local library, one at a time. Complete first boot, use shared networking initially, detach all extra volumes and shares, and leave room for guest RAM plus disk writes. Keep the original physical Mac, service user, network and disks throughout each save and restore.

1. Run `spook ps -a`, `spook service status` and `spook inspect NAME`. Substitute the running test guest for `NAME`. Find `saveRestoreConfigurationSupported`. Stop the disk test if false or missing. True means Apple accepts the configuration. It cannot rule out a runtime failure.
2. In a persistent guest terminal that survives a network disconnect, run `marker=$(uuidgen)` and `echo "$$ $marker"`. Record the shell PID and marker outside the VM. After each resume, run only `echo "$$ $marker"` in that original shell. A fresh login or a responding IP cannot prove continuity.
3. On the control guest, run `spook pause NAME`. Confirm the paused guest still occupies a slot. Run `spook resume NAME`, check both values, then shut it down cleanly. Confirm it stopped before proceeding.
4. On the second guest, repeat the eligibility and marker checks. Run `spook suspend NAME` **once**. Record the exit code, `spook ps -a`, `spook inspect NAME` and `spook logs NAME --since 10m`. Expect the stages `pausing`, `saving`, `committing` and `stopping`, a saved-state ID, status `suspended` and a released slot.
5. Only after success, run `spook resume NAME`. Look for `restoring` and `resuming`, a running guest with the saved-state ID cleared, correct slot usage and the original PID and marker. Shut down cleanly.

**Stop on failure.** Record the time, command exit status, final guest state and last stage before recovery. A returned save error should leave a surviving guest running after the daemon resumes it. A `runtime failed` event indicates an unexpected exit. Keep a matching VM-process crash report from Console or `/Library/Logs/DiagnosticReports` privately for diagnosis. Never upload memory files or raw crash logs. Do not automatically retry, reboot or discard a save.

### Isolate a failure

Start each comparison with fresh disposable guests. Change one variable at a time. After a crash, review the evidence before starting another case.

- Compare shared networking with no NIC. For a disconnected guest use a test script that records a per-boot random marker, process ID and periodic timestamps. Read the log after clean shutdown. If continuity cannot be checked, mark it inconclusive.
- Compare a layered disk and an independent install of the same guest build. Compare the operator and dedicated service accounts on separately configured hosts with matching hardware and OS where possible.
- Repeat the narrowed case on a second physical Mac. A new SSH login changes the CLI session. The system daemon still owns the VM. Leave login, keychain and security settings unchanged.
- For qualification, require ten consecutive successful cycles across at least two disposable guests per proposed configuration. Include one restore after a clean service restart under the original account on an isolated machine. Any unexplained exit, lost marker, stale replay, slot leak or cold boot fails qualification.

## First boot and native shutdown

The examples use an existing macOS Keychain item named `spook-retest` that the operator can read noninteractively. Replace the function body with your secret provider as needed. Disable shell tracing. Use the same guest password throughout this disposable test.

```sh
guest_secret() { security find-generic-password -s spook-retest -w; }
spook create qa-mac
spook template create qa-clean --from qa-mac
guest_secret | spook run qa-mac --password-stdin --no-input
spook ps -a
spook inspect qa-mac
spook ip qa-mac
spook stop qa-mac
spook ps -a
```

Confirm that the initial password reaches guest setup and never appears in output. Check the account through your own guest access method. A native shutdown can require confirmation. Check guest state before retrying. If it remains running, complete the shutdown inside the guest. Once stopped, exercise a second start without resupplying the password. Stop test machines between cases.

## Verify offline public keys

Use a disposable, unbooted macOS template or a fresh restore. Confirm the registered operator can authorize the signed writer. For the negative check use an unrelated temporary key. Never use a production identity for this test.

```shell
spook create qa-key --user builder --ssh-key ~/.ssh/id_ed25519.pub --offline-keys
spook run qa-key
```

Set the guest password. Startup should return without installing keys over SSH. Once Remote Login starts, connect with your own client using `ssh "builder@$(spook ip qa-key)"`, verify the fingerprint independently and confirm `id -un` returns `builder`. In the guest compare the fingerprint from `ssh-keygen -lf /etc/ssh/spooktacular/authorized_keys/builder` with the intended public key. Check that no copy appeared in the home file.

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

## Check unattended operation

Repeat the first-boot script test on a new guest from an unattended job after its initiating host login ends. Repeat after a host reboot. Verify the guest result independently. Neither the CLI nor the service should open a connection to port 22. Compare the operator’s host trust records before and after VM startup, before opening your own session.

Confirm the CLI rejects `spook ssh qa-mac`, `spook wait qa-mac`, `spook exec qa-mac -- true`, `spook run qa-mac --wait` and `spook doctor --guest qa-mac` as usage errors without changing VM state. Check that `create` rejects `--ssh-key` without `--offline-keys` before installing anything.

### Compare the service accounts

Use two clean, disposable hosts with the same OS build, console login state, network and signed package. Follow the [package installation guide](https://spooktacular.io/docs/documentation/spooktacular/installation/). On the first host use the normal operator as the service user. On the second, supply an existing dedicated non-root local account as the final argument at initial configuration. The operator stays the same. Substitute the approved account name for `_vmservice`.

```sh
sudo /bin/bash /Applications/Spooktacular.app/Contents/Resources/service-control configure "$USER" _vmservice
```

Repeat the command with the same accounts. It should succeed. On the dedicated host only, repeat with `"$USER"` as the final argument instead of the dedicated account. Expect a nonzero exit and a message identifying the saved operator UID and service account. Check that the job still uses the dedicated account and the original operator can list the same VMs.

Use the default library and omit directory sharing, which requires matching accounts. Do not migrate existing data or change ownership. Confirm the service starts and the operator can boot a guest. If either fails, record that stage separately. Leave the Ethernet preference unchanged on both hosts.

As the registered operator, run `spook service status`, `spook doctor --json`, `spook inspect qa-mac` and `spook ip qa-mac`. Repeat the script-only test with a new guest and check the guest result in each configuration. Record whether failure occurred during service access, disk preparation, boot or guest execution. Keep host privacy settings unchanged.

## Cancel a disposable install

Use an unused name on an idle test host. Start `spook create qa-cancel`. During installation, run `spook install cancel qa-wrong` from another terminal and confirm the active operation continues. Run `spook install cancel qa-cancel`. Expect a cancellation acknowledgement, then a nonzero exit from the original create command. Confirm `spook ps -a` contains no partial VM, existing guests remain intact and a new installation with the same name can finish. Repeating cancel after completion must fail and preserve the VM.

For the space safeguard, use only an isolated test volume with a quota and sufficient room on the host. Check the preflight failure at 1 GiB free or less. If a safely bounded fixture is available, exercise the threshold during an install and check cleanup and retry. Never fill the host startup disk. Record untested cases.

## Fresh and prepared templates

Use `spook create qa-fresh --from qa-clean --ephemeral --no-remote-login`, then pipe the guest password into `spook run qa-fresh --password-stdin --no-input`. Compare the instance ID, MAC address and reserved IP with `qa-mac`. The clone must have its own identity. Confirm a normal shutdown removes the ephemeral VM and leaves the template intact.

Only use a prepared template that is safe to duplicate in isolation. A booted image can include credentials and host keys. Attempting to stage user data or offline keys on that template should fail before publication. If you need to start a prepared clone, rotate inherited credentials independently before allowing inbound connections.

## Inventory and host load

On a disposable host with two running guests, compare `spook ps -a --json` and `spook stats --json`. Confirm guest names, states, configured resources and uptime with Remote Login disabled. In `spook top`, press Return to display the selected address. Compare with `spook ip NAME`. Interrupt `spook stats --watch --interval 1` and confirm that both guests keep running.

## Runner scripts and error handling

Review the [runner examples](../../examples/README.md) in the matching source checkout. Test one disposable guest at a time. Use the `guest_secret` function described above. To inspect the result via SSH, use a disposable account and verify host trust first.

```sh
spook create qa-runner --user builder --user-data ./examples/github-runner.sh
guest_secret | spook run qa-runner --password-stdin --no-input
```

Inside the guest, expect exit code zero in `/private/var/db/com.spooktacular.user-data/exit-code` and a working `~/actions-runner/bin/Runner.Listener --version` as `builder`. Check ownership. No runner should register itself. Repeat with `gitlab-runner.sh` on another fresh guest and check `~/bin/gitlab-runner --version`.

On a disposable copy of the script, change one checksum digit. A fresh guest should report a failure and leave the runner uninstalled. Restart the guest and check that the job does not run again.

Remove only resources created for the test. Inventory guests, templates, snapshots, mounted disks and billable AWS resources before cleanup. Keep rollback copies until recovery is verified.
