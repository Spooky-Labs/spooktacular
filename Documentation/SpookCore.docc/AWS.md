# Deploy on AWS EC2 Mac

Run two independent macOS guests on one EC2 Mac, choose where their disks live, and check storage access before installing a runner.

## Overview

Start with the default library on the Mac’s root EBS volume. This is the shortest path to a working headless host. You can keep a development VM on one Xcode version and rebuild a second VM for CI.

> Important: In the v0.5.0 EC2 test on an M2 Pro with macOS 27.2.1, the default library worked with System Integrity Protection enabled. In the initial headless test, the service could not open two additional APFS volumes. A later test ran a guest on each volume after both a Full Disk Access grant and a graphical login. That test changed two conditions. It establishes neither as a general requirement and does not verify snapshot recovery.

### Prepare one host

1. Choose an Apple silicon [EC2 Mac Dedicated Host](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-mac-instances.html) and a compatible macOS 27 or later image. Check capacity, quota and image availability in the same Availability Zone before allocating. AWS allows one Mac instance per host and requires a minimum 24-hour host allocation.
2. [Launch the Mac instance](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/mac-instance-launch.html) with an encrypted root disk. Budget for the host OS, cached restore image, installed guests, snapshots and growth. Keep a reserve for host updates and temporary writes.
3. Restrict SSH to your management path. Provide outbound DNS and HTTPS to Apple, Homebrew and the services your workloads use. A private subnet needs an approved outbound route, such as a NAT gateway. Check security groups, network ACLs and VPC policies.
4. [Connect to the Mac](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/connect-to-mac-instance.html) as the intended operator. Install Homebrew if needed. Run the commands below on the Mac. The signed package installs the local service. Spooktacular needs no AWS credentials to run a VM.

```shell
uname -m
sw_vers -productVersion
df -h /
```

### Install over SSH

Run Homebrew as the Mac user who will manage the VMs. On a clean AWS-provided macOS AMI, [`ec2-user` has passwordless sudo](https://builder.aws.com/content/2duUtYq4ENzOLGLdEg0A3aeyCuj/connect-to-an-amazon-ec2-mac-instance). Homebrew still invokes Apple’s installer with administrator privileges. You can complete the installation over SSH without setting a local password or opening a desktop session.

Install from the [Spooky Labs tap](https://github.com/Spooky-Labs/homebrew-tap). The full name [limits trust to this cask](https://docs.brew.sh/Tap-Trust).

```shell
brew install --cask spooky-labs/tap/spooktacular
```

**Custom AMIs and unattended installs.** Before installing, run `sudo -n -k /usr/bin/true` as the intended operator. This checks whether the account can run that command without a password, ignoring cached credentials. If it fails, stop the deployment and check the host’s policy. On hosts with command-specific rules, also confirm that the installer and service setup are allowed. Keep passwords out of scripts and EC2 user data. For an interactive install, see <doc:Installation>.

Spooktacular uses a [system LaunchDaemon](https://developer.apple.com/documentation/servicemanagement) so the service can start on demand before a graphical login. On first install the cask configures `spookd` to run as the installing user. Close the SSH session when you’re done. Running VMs continue in the background.

### Verify the host

Run these commands as the same user, without `sudo`.

```shell
spook --version
spook service status
spook doctor --json
spook ps -a
```

Expect `arm64`, a supported OS, matching client and service versions, and an online `spookd`. If Homebrew lists the cask but the CLI is missing, check the package receipt as described in <doc:Installation>. Resolve failed checks before continuing. Choose the library location before pulling an image or creating guests.

### Choose an EBS layout

**Root EBS volume.** Leave the defaults in place for the first deployment. Spooktacular stores the library under `/Library/Application Support/Spooktacular`. Each VM has its own virtual disk. Both share the root volume’s capacity and EBS snapshot boundary. If space is the constraint, [expand the EBS volume and APFS container](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/mac-instance-increase-volume.html) after taking a backup and identifying the correct device. This keeps the library at the same path and requires no Spooktacular privacy changes.

**One additional EBS volume for the library.** Use this when the cache, templates, guest disks, local snapshots and named data volumes should share a separate capacity budget. Prepare an empty, service-owned APFS directory with mode `0700` on a verified mount. The current library must also be empty and idle. On a fresh host, preview the change first.

```shell
diskutil info /Volumes/VMs
spook --dry-run config set storage.path /Volumes/VMs/Library
```

Only after the preview succeeds, use `spook config set storage.path /Volumes/VMs/Library` to select it. This does not move existing VMs. The host retains service state. Remount the registered volume before starting the service after a reboot. Treat this layout as unverified on headless EC2 Macs until you test access and restart.

**One additional EBS volume per persistent VM.** Choose this layout to back up or restore one guest separately. Attach the volumes to the Mac in its Availability Zone. macOS mounts each filesystem and `spookd` manages VM files on it. The guest sees a virtual disk. AWS device identifiers stay on the host. The primary library still needs space for cached images and templates. A local restore image supplied with `--ipsw` is staged on the destination, so allow space there for both the image and the install. Ephemeral guests cannot use `--storage`.

Follow the [volume preparation checklist](https://github.com/Spooky-Labs/spooktacular/blob/main/docs/ec2-storage.md#prepare-the-mac) for two blank, encrypted gp3 volumes. Record each EBS ID, APFS UUID and mount path. The root disk can also appear as external. Never identify a disk by enumeration order or format a restored volume.

**Guest data disks.** `spook volume create` makes a virtual data disk in the library. Attach it with `run --volume` for each boot. Back it up separately from a VM placed on its own EBS volume. A read-only `--share` exposes a host directory for that boot. Neither option attaches an AWS block device directly to a guest.

### Check storage from the daemon

For a per-VM test, check both mount points, UUIDs, ownership and available space. Each existing `Spooktacular` folder should be empty, owned by the service account and mode `0700`.

```shell
diskutil info /Volumes/SpookA
diskutil info /Volumes/SpookB
df -h / /Volumes/SpookA /Volumes/SpookB
ls -lde /Volumes/SpookA/Spooktacular /Volumes/SpookB/Spooktacular
```

With v0.5.1 or later, ask the signed service to list each prepared folder before placing guests. Keep the host desktop visible if you are using an interactive session. macOS may show a privacy prompt. The check times out after five seconds and leaves the folder untouched. Resolve a pending prompt before retrying.

```shell
spook doctor --storage /Volumes/SpookA
spook doctor --storage /Volumes/SpookB
```

If you have a stopped, persistent VM in the primary library and the installer is idle, substitute its name for `dev`. These previews ask the daemon to validate the source and inspect each prepared destination. Leave `--dry-run` in place.

```shell
spook --dry-run storage move dev --storage /Volumes/SpookA
spook --dry-run storage move dev --storage /Volumes/SpookB
```

A move preview requires an existing, readable, empty folder in v0.5.1. Earlier previews could skip missing folders. A create preview only checks client arguments. Neither preview tests writes. Use a disposable install on a verified empty target for the write test. See <doc:IndependentStorage>.

### Diagnose TCC and Full Disk Access on macOS

Transparency, Consent, and Control (TCC) is a separate check from filesystem ownership. A successful directory listing over SSH proves what the shell can read. The service runs in a different context. [Apple explains](https://developer.apple.com/forums/thread/678819) why a background process can receive a denial without a prompt.

First rule out a missing mount, disabled ownership, a wrong UUID, insufficient space and the wrong service account. To correlate a failed preview with macOS privacy decisions, inspect recent logs locally. Redact paths and identifiers before sharing excerpts.

```shell
sudo log show --last 5m --style compact --predicate 'process == "tccd" AND (eventMessage CONTAINS[c] "spook" OR eventMessage CONTAINS[c] "com.spooktacular.app")'
```

**No change to privacy settings.** If the intended operation succeeds, leave permissions alone. If the mount is denied and policy changes are out of scope, keep the default library on root EBS. Missing or redacted log entries are inconclusive. The reported `SystemPolicyAllFiles` denial identifies a check macOS made. It does not prove that broad access is the only solution.

**Can the service create its own files?** [Apple documents implicit access to files an app creates on a removable volume](https://developer.apple.com/documentation/bundleresources/information-property-list/nsremovablevolumesusagedescription). On the tested Mac, `diskutil` reported external, fixed media and TCC logged `SystemPolicyAllFiles`. An external device need not be removable. Do not assume this exception applies to EBS. The [test without privacy changes](https://github.com/Spooky-Labs/spooktacular/blob/main/docs/ec2-storage.md#test-without-changing-privacy-settings) compares a new service-created folder with an operator-created one. Use only fresh test mounts. Keep existing VM directories intact.

**Interactive administration.** If your policy permits a grant, use [AWS’s SSH-tunneled Screen Sharing procedure](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/connect-to-mac-instance.html). In System Settings, open Privacy & Security. Inspect Files & Folders for the responsible signed app and a relevant volume control if one is available. A GUI session alone does not authorize a launch daemon. Reserve Full Disk Access for an explicitly approved, verified need. It covers substantially more than the VM folders.

**Managed hosts.** On an enrolled Mac, ask the device administrator to match the responsible signed code and its code requirement. [Apple’s privacy policy services](https://developer.apple.com/documentation/devicemanagement/privacypreferencespolicycontrol/services-data.dictionary) distinguish `SystemPolicyRemovableVolumes` and `SystemPolicyAllFiles`. Test the narrower policy only if the OS classifies the volume accordingly. Neither policy has been validated for this EC2 configuration. Both change effective permissions.

**Check headless startup separately.** On one test host, after the operator account acquired a password and secure token, even a root-library VM failed before graphical login with `SecKeyCreateRandomKey` error `-25308` (`errSecInteractionNotAllowed`). Boot succeeded after login. This is a separate symptom from a volume access denial. Record the console user with `stat -f %Su /dev/console` and repeat a root-library boot over SSH before and after an authorized login. See [Apple’s keychain guidance](https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains).

After any approved change, repeat the same daemon operation and a disposable guest boot, then retest after a planned reboot before anyone signs in graphically. Keep SIP enabled. Never edit the TCC database, relax directory permissions or run the service as root to resolve this error.

### Boot and verify a guest

For the default library, use an unused VM name and a public key whose private half is available to OpenSSH on the host. Provision on a trusted network. If you already created a guest on dedicated storage, skip `create` and use its name below. Supply `run --ssh-key` only on first boot. For a later boot use `spook run dev --wait` and follow <doc:GuestAccess> if you need to authorize a key.

```shell
spook create dev
spook run dev --ssh-key ~/.ssh/id_ed25519.pub --wait
spook exec dev --no-input -- sw_vers
spook exec dev --no-input -- curl -fsSI --max-time 25 https://github.com/
spook network list
```

Set the guest password at first boot. `--wait` checks the SSH greeting. The first `exec` verifies authentication. The second checks HTTPS from inside the guest. Check each recipe’s actual endpoints and redirects too. If downloads fail, check DNS, TLS trust, proxy rules, outbound TCP 443 and VPC routing. Guest HTTPS worked at host MTU 9001 in the retest. The MTU alone cannot diagnose a routing failure.

Repeat with a second name such as `build`. Two macOS guests can be active, including paused guests. The host can reach each guest over its private subnet. Check routing and firewall rules before trusting guest isolation. Keep the service local to the host.

### Run a guest script without SSH

EC2 user data runs on the host. To run a separate Bash file **inside a new macOS guest**, give the operator read access to a trusted file such as `/Users/ec2-user/setup.sh`. Use the installed CLI and service from the same build. If the host script runs as root and the registered operator is `ec2-user`, create the VM as follows.

```shell
sudo -n -H -u ec2-user -- /usr/local/bin/spook create worker \
  --user-data /Users/ec2-user/setup.sh --no-remote-login --no-input
```

The service mounts the new guest’s Data volume before boot. The CLI calls the signed writer under sudo to install two guest files with root ownership. The operator needs noninteractive sudo for this step and macOS must allow disk access. Check both permissions before automating. An interactive Mac can request administrator authorization during creation. A dry run validates the input file only.

For first boot, pipe one password line from your secret provider into `sudo -n -H -u ec2-user -- /usr/local/bin/spook run worker --password-stdin --no-input`. Protect the password as you would any administrator credential. Remote Login is disabled in this example, so omit SSH waits and arrange another way to observe the workload.

The guest runs the file with `/bin/bash` as root once the first account and home directory exist. The job makes one attempt per disk and removes the script and launch job on normal exit, including script errors. It waits up to about three minutes for the account. It does not wait for networking or a desktop session. Handle those dependencies in the script and send a completion signal to your own service if required.

A successful `run` means the VM started. To check the result from inside the guest, read `/private/var/db/com.spooktacular.user-data/exit-code` as root. Account timeout records 75. A power loss after the job claims the directory can leave no exit code and no automatic retry. Recreate from a clean base to try again.

Use a fresh restore or a template captured before first boot. Supply a nonempty UTF-8 file of at most 1 MiB without NUL bytes. Never put credentials in the script. An image copied before execution carries the script with it, and each restored copy can run it again.

### Give an operator SSH access before guest boot

For a fresh macOS guest, provide a public key file readable by the registered operator. From host user data running as root, invoke the installed CLI as that operator.

```shell
sudo -n -H -u ec2-user -- /usr/local/bin/spook create worker-keyed --user builder --ssh-key /Users/ec2-user/builder.pub --offline-keys --no-input
```

The operator must be able to run the signed writer with noninteractive sudo. Keep the private key off the guest. Supply the first-boot password as above, using `worker-keyed` as the VM name. No SSH connection or Ethernet policy change is needed to install the public key. Verify the guest host key before relying on batch login. See <doc:GuestAccess> for the key locations and revocation steps.

### Check automation after disconnecting

On v0.5.5 or later, provision the guest and verify its SSH host key before running this check. Use the actual job account and its normal credentials. Run each command independently and capture its exit status.

```sh
spook wait dev --authenticated --timeout 120
spook doctor --guest dev --json
spook wait dev --https github.com --timeout 120
```

Repeat after the initiating SSH session closes and after a planned reboot, once the VM is running again. A forwarded SSH agent may disappear at logout. For a stopped, provisioned guest, use `spook run dev --wait-authenticated --timeout 120`. The check opens a fresh OpenSSH connection. It requires working login credentials and verifies that the boot did not change. Doctor reports the SSH greeting and batch login separately. A greeting denial can still fail doctor even when login works.

Keep plain `--wait` for a greeting check. Starting in v0.5.4, if macOS explicitly denies the daemon Local Network access, the CLI tries the greeting in the job’s session. Neither a successful interactive check nor a purpose string guarantees unattended access.

Apple describes how Terminal, SSH, launch daemons and launch agents differ in [TN3179](https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy). A timeout alone cannot establish a privacy denial. Local Network access and access to an external volume are separate permissions. See <doc:GuestAccess>.

For new macOS runners on v0.5.6 or later, let key installation or clone rotation wait for SSH. A separate plain `wait` can fail in the same job that successfully provisions the guest. See <doc:GuestAccess> for the OpenSSH check and its trust requirements.

For a controlled comparison, use the [EC2 Mac retest checklist](https://spooktacular.io/ec2-retest.md). Apple documents a system-wide Ethernet exception. Its applicability to a particular VM network needs validation. The installer and CLI leave this setting unchanged.

### Run CI and recover from failure

Follow <doc:GuestAccess> for noninteractive login and <doc:Environments> for runner setup. Review recipes before execution. Register each runner separately. Keep credentials out of templates, shell arguments and logs. Before accepting untrusted jobs, verify guest access to other guests, host services and [EC2 instance metadata](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/configuring-instance-metadata-options.html) is blocked. Test without retrieving credentials. Review [GitHub’s runner security guidance](https://docs.github.com/en/actions/reference/security/secure-use).

If installation stalls, check `df -h` on the library and destination, `spook system df`, `spook events --once` and `spook logs dev --since 10m`. In v0.5.0, the storage check can pass before a later disk-full failure. Interrupting the CLI can leave the daemon installing. Avoid concurrent retries and preserve the installation directory. Recover space outside the active VM files and confirm the operation has ended before retrying.

For unattended shutdown, follow <doc:Lifecycle> to supply the guest administrator password through a trusted pipe to `spook stop dev --ssh --password-stdin --no-input`. Confirm `stopped` with `spook ps -a`. Never force power off to take a backup.

### Prove recovery before scaling

Use the [EC2 recovery test](https://github.com/Spooky-Labs/spooktacular/blob/main/docs/ec2-storage.md#prove-isolation-and-recover-a) on disposable guests. Stop A cleanly and unmount its dedicated filesystem before [taking an EBS snapshot](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-creating-snapshot.html). Keep B running and check its marker hash throughout. Restore A with the original disk offline. Verify its identity, SSH fingerprint, marker hash and local snapshots. A restored filesystem may retain its original UUID. Check the EBS ID separately.

Repeat after a reboot and on the intended host model before rolling out to a fleet. Track installed versions, mount identities, available capacity and guest readiness per host. After storage and recovery pass, follow <doc:Benchmarking> to compare the host and guest on the same EBS volume.

When retiring the test, preserve required data and check volume retention settings before terminating the instance. Release the Dedicated Host when eligible. Review retained EBS volumes, snapshots, public addresses and NAT gateways for ongoing charges.
