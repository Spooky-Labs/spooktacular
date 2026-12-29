# Deploy on AWS EC2 Mac

Run two independent macOS guests on one EC2 Mac, choose where their disks live, and check storage access before installing a runner.

Start with the default library on the Mac’s root EBS volume. This is the shortest path to a working headless host. You can keep a development VM on one Xcode version and rebuild a second VM for CI.

Check access to additional EBS volumes from the signed service before placing a VM there. The operator’s SSH session and the service can have different permissions. Keep System Integrity Protection enabled. Test recovery separately on disposable data.

## Prepare one host

1. Choose an Apple silicon [EC2 Mac Dedicated Host](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-mac-instances.html) and a compatible macOS 27 or later image. Check capacity, quota and image availability in the same Availability Zone before allocating. AWS allows one Mac instance per host and requires a minimum 24-hour host allocation.
2. [Launch the Mac instance](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/mac-instance-launch.html) with an encrypted root disk. Budget for the host OS, cached restore image, installed guests, snapshots and growth. Keep a reserve for host updates and temporary writes.
3. Restrict SSH to your management path. Provide outbound DNS and HTTPS to Apple, Homebrew and the services your workloads use. A private subnet needs an approved outbound route, such as a NAT gateway. Check security groups, network ACLs and VPC policies.
4. [Connect to the Mac](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/connect-to-mac-instance.html) as the intended operator. Install Homebrew if needed. Run the commands below on the Mac. The signed package installs the local service. Spooktacular needs no AWS credentials to run a VM.

```shell
uname -m
sw_vers -productVersion
df -h /
```

## Install over SSH

Run Homebrew as the Mac user who will manage the VMs. On a clean AWS-provided macOS AMI, [`ec2-user` has passwordless sudo](https://builder.aws.com/content/2duUtYq4ENzOLGLdEg0A3aeyCuj/connect-to-an-amazon-ec2-mac-instance). Homebrew still invokes Apple’s installer with administrator privileges. You can complete the installation over SSH without setting a local password or opening a desktop session.

Install from the [Spooky Labs tap](https://github.com/Spooky-Labs/homebrew-tap). The full name [limits trust to this cask](https://docs.brew.sh/Tap-Trust).

```shell
brew install --cask spooky-labs/tap/spooktacular
```

**Unattended Homebrew installs.** Before installing, run `sudo -n -k /usr/bin/true` as the intended operator. This checks whether the account can run that command without a password, ignoring cached credentials. If it fails, stop the deployment and check the host’s policy. On hosts with command-specific rules, also confirm that the installer and service setup are allowed. Keep passwords out of scripts and EC2 user data. For an interactive install, see [Installation](Installation.md).

Spooktacular uses a [system LaunchDaemon](https://developer.apple.com/documentation/servicemanagement) so the service can start on demand before a graphical login. On first install the cask configures `spookd` to run as the installing user. Close the SSH session when you’re done. Running VMs continue in the background.

## Install from EC2 user data

[AWS EC2 macOS Init](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-mac-instances.html) runs at boot. On a custom AMI, check that [user data execution](https://github.com/aws/ec2-macos-init#userdata) is enabled. When the script runs as root, install the same signed package directly. Choose an existing non-root operator explicitly. Using `$USER` here would select root.

For a clean host, stage the [verified package](../Reference/Homebrew.md#install-the-package-directly) in a root-only directory and set `SPOOK_PKG` to its absolute path. This example uses the standard `ec2-user` account. Replace it consistently if your AMI uses another operator.

```bash
set -eu
test "$(id -u)" -eq 0
test "$(id -u ec2-user)" -ne 0
/usr/sbin/installer -pkg "${SPOOK_PKG:?Set the verified package path}" -target /
/bin/bash /Applications/Spooktacular.app/Contents/Resources/service-control configure ec2-user
/usr/bin/sudo -n -H -u ec2-user -- /usr/local/bin/spook service status
```

Root installs the package and configures the service. The last command switches to the operator for the XPC check. Run setup once. On upgrade, stop guests first and let the installer restore the saved accounts.

If user data runs again, keep the same operator. Omitting the service account preserves a dedicated account set at initial installation. In 0.8.1 and later, a conflicting account makes `configure` exit nonzero. Stop the script and check the saved identities before starting guests. If a previous installation failed, [check for mixed versions](Installation.md#repair-a-version-mismatch) first.

The service configuration tool installs a system job in `/Library/LaunchDaemons`. This supports startup before a desktop login. Apple documents a separate [administrator approval step for LaunchDaemons registered with SMAppService](https://developer.apple.com/documentation/servicemanagement/smappservice/register%28%29). Spooktacular uses the [package installation method](https://developer.apple.com/forums/thread/771162). The job’s app association identifies Spooktacular in System Settings and grants no disk access.

## Verify the host

Run these commands as the registered operator, without `sudo`. On a standard [EC2 Mac](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/connect-to-mac-instance.html) this is usually `ec2-user`. A separate service account owns the VM files if you selected one during configuration.

```shell
spook --version
spook service status
spook doctor --json
spook ps -a
```

Expect `arm64`, a supported OS, matching client and service versions, and an online `spookd`. If Homebrew lists the cask but the CLI is missing, check the package receipt as described in [Installation](Installation.md). Resolve failed checks before continuing. Choose the library location before pulling an image or creating guests.

## Choose an EBS layout

**Root EBS volume.** Leave the defaults in place for the first deployment. Spooktacular stores the library under `/Library/Application Support/Spooktacular`. Each VM has its own virtual disk. Both share the root volume’s capacity and EBS snapshot boundary. If space is the constraint, [expand the EBS volume and APFS container](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/mac-instance-increase-volume.html) after taking a backup and identifying the correct device. This keeps the library at the same path and requires no Spooktacular privacy changes.

**One additional EBS volume for the library.** Use this when the cache, templates, guest disks, local snapshots and named data volumes should share a separate capacity budget. Prepare an empty, service-owned APFS directory with mode `0700` on a verified mount. The current library must also be empty and idle. On a fresh host, preview the change first.

```shell
diskutil info /Volumes/VMs
spook --dry-run config set storage.path /Volumes/VMs/Library
```

Only after the preview succeeds, use `spook config set storage.path /Volumes/VMs/Library` to select it. This does not move existing VMs. The host retains service state. Remount the registered volume before starting the service after a reboot. Treat this layout as unverified on headless EC2 Macs until you test access and restart.

**One additional EBS volume per persistent VM.** Choose this layout to back up or restore one guest separately. Attach the volumes to the Mac in its Availability Zone. macOS mounts each filesystem and `spookd` manages VM files on it. The guest sees a virtual disk. AWS device identifiers stay on the host. The primary library still needs space for cached images and templates. A local restore image supplied with `--ipsw` is staged on the destination, so allow space there for both the image and the install. Ephemeral guests cannot use `--storage`.

Follow the [volume preparation checklist](../Testing/EC2Storage.md#prepare-the-mac) for two blank, encrypted gp3 volumes. Record each EBS ID, APFS UUID and mount path. The root disk can also appear as external. Never identify a disk by enumeration order or format a restored volume.

**Guest data disks.** `spook volume create` makes a virtual data disk in the library. Attach it with `run --volume` for each boot. Back it up separately from a VM placed on its own EBS volume. A read-only `--share` exposes a host directory for that boot. Neither option attaches an AWS block device directly to a guest.

## Check storage from the daemon

For a per-VM test, check both mount points, UUIDs, ownership and available space. For a new placement, prepare an empty `Spooktacular` folder owned by the service account with mode `0700`. Leave existing guest data in place.

```shell
diskutil info /Volumes/SpookA
diskutil info /Volumes/SpookB
df -h / /Volumes/SpookA /Volumes/SpookB
ls -lde /Volumes/SpookA/Spooktacular /Volumes/SpookB/Spooktacular
```

Ask the signed service to list each prepared folder before placing guests. Keep the host desktop visible if you are using an interactive session. macOS may show a privacy prompt. The check times out after five seconds and leaves the folder untouched. Resolve a pending prompt before retrying.

```shell
spook doctor --storage /Volumes/SpookA
spook doctor --storage /Volumes/SpookB
```

If you have a stopped, persistent VM in the primary library and the installer is idle, substitute its name for `dev`. These previews ask the daemon to validate the source and inspect each prepared destination. Leave `--dry-run` in place.

```shell
spook --dry-run storage move dev --storage /Volumes/SpookA
spook --dry-run storage move dev --storage /Volumes/SpookB
```

A move preview requires an existing, readable, empty folder. A create preview only checks client arguments. Neither preview tests writes. Use a disposable install on a verified empty target for the write test. See [One disk per guest](IndependentStorage.md).

## Verify unattended startup

A running LaunchDaemon can answer `spook service status` before macOS mounts an additional EBS volume. Check the host again after a planned reboot, before opening Screen Sharing or mounting anything manually. Use the operator account and replace `SpookA` with your registered mount.

```shell
stat -f %Su /dev/console
spook service status
diskutil info /Volumes/SpookA
spook doctor --storage /Volumes/SpookA --json
spook ps -a
```

1. Record whether a desktop session exists. [Automatic login](https://support.apple.com/en-us/102316) creates a session at startup. Record that case separately from a boot before login.
2. Check the EBS attachment, exact mount point, APFS UUID and ownership. If a mount is absent, stop. Never create a substitute folder on the root disk. Review the host’s mount policy with its administrator. [Apple’s Disk Arbitration source](https://github.com/apple-oss-distributions/DiskArbitration/blob/main/diskarbitrationd/DASupport.m) shows that `AutomountDisksWithoutUserLogin` can affect external and removable disks across the host. Spooktacular leaves that preference unchanged.
3. With 0.8.2 or later, read the storage checks in order. The service compares the UUID to any registration at that path and checks folder ownership and mode before listing the directory. On failure, read `remedy` and stop the startup job. Verify an unregistered UUID independently.
4. After the checks pass, start one disposable guest and confirm its workload and stored data. An SSH session on the host only shows what that session can access. Repeat the check from the actual unattended job before admitting work.

## Diagnose TCC and Full Disk Access on macOS

Transparency, Consent, and Control (TCC) is a separate check from filesystem ownership. The signed app’s [removable volume description](https://developer.apple.com/documentation/bundleresources/information-property-list/nsremovablevolumesusagedescription) explains a potential prompt. It grants no permission. A successful directory listing over SSH proves what the shell can read. The service runs in a different context. [Apple explains](https://developer.apple.com/forums/thread/678819) why a background process can receive a denial without a prompt.

First rule out a missing mount, disabled ownership, a wrong UUID, insufficient space and the wrong service account. To correlate a failed preview with macOS privacy decisions, inspect recent logs locally. Redact paths and identifiers before sharing excerpts.

```shell
sudo log show --last 5m --style compact --predicate 'process == "tccd" AND (eventMessage CONTAINS[c] "spook" OR eventMessage CONTAINS[c] "com.spooktacular.app")'
```

**No change to privacy settings.** If the intended operation succeeds, leave permissions alone. If the mount is denied and policy changes are out of scope, keep the default library on root EBS. Missing or redacted log entries are inconclusive. The reported `SystemPolicyAllFiles` denial identifies a check macOS made. It does not prove that broad access is the only solution.

**Can the service create its own files?** [Apple documents implicit access to files an app creates on a removable volume](https://developer.apple.com/documentation/bundleresources/information-property-list/nsremovablevolumesusagedescription). Use the service name in the privacy log to identify the permission macOS evaluated. A disk’s external location alone cannot establish which policy applies. Do not assume this exception applies to EBS. The [test without privacy changes](../Testing/EC2Storage.md#test-without-changing-privacy-settings) compares a new service-created folder with an operator-created one. Use only fresh test mounts. Keep existing VM directories intact.

**Interactive administration.** If your policy permits a grant, use [AWS’s SSH-tunneled Screen Sharing procedure](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/connect-to-mac-instance.html). In System Settings, open Privacy & Security. Inspect Files & Folders for the responsible signed app and a relevant volume control if one is available. A GUI session alone does not authorize a launch daemon. Reserve Full Disk Access for an explicitly approved, verified need. It covers substantially more than the VM folders.

**Managed hosts.** On an enrolled Mac, ask the device administrator to match the responsible signed code and its code requirement. [Apple’s privacy policy services](https://developer.apple.com/documentation/devicemanagement/privacypreferencespolicycontrol/services-data.dictionary) distinguish `SystemPolicyRemovableVolumes` and `SystemPolicyAllFiles`. Test the narrower policy only if the OS classifies the volume accordingly. Neither policy has been validated for this EC2 configuration. Both change effective permissions.

**Check headless startup separately.** If even a root-library VM fails before graphical login with `SecKeyCreateRandomKey` error `-25308` (`errSecInteractionNotAllowed`), check whether the failure depends on the operator’s login session. This is a separate symptom from a volume access denial. Record the console user with `stat -f %Su /dev/console` and repeat a root-library boot over SSH before and after an authorized login. See [Apple’s keychain guidance](https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains).

After any approved change, repeat the same daemon operation and a disposable guest boot, then retest after a planned reboot before anyone signs in graphically. Keep SIP enabled. Never edit the TCC database, relax directory permissions or run the service as root to resolve this error.

## Choose how the guest starts

Run `spook` as the registered operator. For a fresh macOS VM, stage a script, a public key or both during creation. Choose one of the examples below. For an existing guest, skip creation and check its access settings in [Connect from CI or an EC2 Mac](GuestAccess.md). Up to two macOS guests can be active, including paused guests.

## Run a guest script without SSH

![The host stages files before boot. After startup, the guest waits for the account and runs Bash locally.](../Assets/job.svg)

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

## Give an operator SSH access before guest boot

For a fresh macOS guest, provide a public key file readable by the registered operator. From host user data running as root, invoke the installed CLI as that operator.

```shell
sudo -n -H -u ec2-user -- /usr/local/bin/spook create worker-keyed --user builder --ssh-key /Users/ec2-user/builder.pub --offline-keys --no-input
```

The operator must be able to run the signed writer with noninteractive sudo. Keep the private key off the guest. Supply the first-boot password as above, using `worker-keyed` as the VM name. No SSH connection or Ethernet policy change is needed to install the public key. Verify the guest host key before relying on batch login. See [Connect from CI or an EC2 Mac](GuestAccess.md) for the key locations and revocation steps.

## Check automation after disconnecting

For the keyed example, add `--user-data /Users/ec2-user/setup.sh` to the same create command if you also need a script. Leave Remote Login enabled.

Check `spook ps -a` and `spook ip worker-keyed` as the registered operator. The daemon continues running the guest after you disconnect. Neither process probes port 22. If you want remote access, connect from the host with your own client after verifying the fingerprint independently.

```shell
ssh "builder@$(spook ip worker-keyed)"
```

For CI, test the workload signal after the initiating host session closes and after rebooting and starting the VM again. A forwarded SSH agent may disappear with its session. A script-only guest can report its result directly to your CI system without a Remote Login session or a host Ethernet privacy exception. See the [EC2 Mac retest checklist](https://spooktacular.io/ec2-retest.md).

## Run CI and recover from failure

Follow [Connect from CI or an EC2 Mac](GuestAccess.md) for noninteractive login and [Install a runner at first boot](RunnerSetup.md) for runner setup. Review each Bash script before execution. Register each runner separately. Keep credentials out of templates, shell arguments and logs. Before accepting untrusted jobs, verify guest access to other guests, host services and [EC2 instance metadata](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/configuring-instance-metadata-options.html) is blocked. Test without retrieving credentials. Review [GitHub’s runner security guidance](https://docs.github.com/en/actions/reference/security/secure-use).

If installation stalls, check `df -h` on the library and destination, `spook system df`, `spook events --once` and `spook logs worker-keyed --since 10m`. A storage check can pass before a later disk-full failure. Interrupting the CLI can leave the daemon installing. Avoid concurrent retries and preserve the installation directory. Recover space outside the active VM files and confirm the operation has ended before retrying.

Plan for a native shutdown confirmation dialog. For unattended jobs, have the guest report completion and shut itself down after the job drains. See [Stop and restart a guest safely](Lifecycle.md).

## Add EC2 Macs to a cluster

Verify each host independently before [enrolling it in Server](Server.md). The connector runs as the registered operator, including when installed for startup at boot. Keep administrative credentials and device tokens out of EC2 user data. Verify the host reports fresh inventory after reboot and that its VM storage is available before resuming assignments.

[Desktop inventory](Desktop.md#share-network-and-ec2-details) can include EC2 and network details when explicitly enabled. To prepare identical builders, [pull the same approved digest](Registry.md) on each Mac and pin each host’s own template UUID in its [launch profile](LaunchTemplates.md).

## Prove recovery before scaling

Use the [EC2 recovery test](../Testing/EC2Storage.md#prove-isolation-and-recover-a) on disposable guests. Stop A cleanly and unmount its dedicated filesystem before [taking an EBS snapshot](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-creating-snapshot.html). Keep B running and check its marker hash throughout. Restore A with the original disk offline. Verify its identity, SSH fingerprint, marker hash and local snapshots. A restored filesystem may retain its original UUID. Check the EBS ID separately.

Repeat after a reboot and on the intended host model before rolling out to a fleet. Track installed versions, mount identities, available capacity and guest readiness per host. After storage and recovery pass, follow [Benchmark on AWS](../Testing/Benchmarking.md) to compare the host and guest on the same EBS volume.

When retiring the test, preserve required data and check volume retention settings before terminating the instance. Release the Dedicated Host when eligible. Review retained EBS volumes, snapshots, public addresses and NAT gateways for ongoing charges.
