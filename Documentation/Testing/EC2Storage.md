# 💾 Test independent VM storage on EC2 Mac

Verify that a second guest can keep running while you restore the first guest from an EBS snapshot. Use disposable volumes. If access fails, keep the default library on root EBS and follow the [deployment guide](../Guides/AWS.md).

![Keep one guest running during recovery of the other guest’s EBS volume.](../Assets/guest-storage.svg)

Install the matching CLI and service for the build under test. For a published version, follow this guide at its release tag. Run `spook create --help`, `spook storage --help`, `spook service status`, `spook doctor` and `spook ps -a` before starting. Use two disposable VM names on an idle test Mac. Leave any existing guests alone.

## Prepare the Mac

Use an Apple silicon EC2 Mac running macOS 27 or later. Leave the primary library, registry, cached IPSW and templates on the root disk. Allow enough space there for the download. Each additional volume holds one persistent VM under `Spooktacular/machine`, including its boot image, overlays, configuration, machine identifier, hardware model and auxiliary storage. Local snapshots live beside it under `Spooktacular/snapshots`.

1. [Attach two encrypted EBS volumes](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-attaching-volume.html) to the Mac instance in its Availability Zone. For this test, start with two empty 100 GiB gp3 volumes for the default 64 GiB guest disks. Allow additional space for snapshot writes and full copies. Verify [DeleteOnTermination](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/preserving-volumes-on-termination.html) is false for persistent data. Retained EBS volumes and snapshots incur charges.
2. Attach one at a time. Compare the AWS attachment inventory, `diskutil list` before and after, and `diskutil info` for each identified device. The root disk is also external. Disk numbers can change. On hosts exposing the NVMe serial, use `ioreg -r -c IONVMeController -l` to compare the serial with the EBS ID (the serial may omit the hyphen). Confirm the device mapping again after each reboot. Stop if you cannot verify which device belongs to which EBS ID.
3. Only for verified blank volumes, use Disk Utility to format each as GUID Partition Map with one APFS volume. Name them `SpookA` and `SpookB`. **Never format a restored disk.** Confirm both paths are actual mount points. Record each EBS ID, APFS volume UUID, mount point, KMS key, host type and VM name outside the host. A restored disk can carry the original filesystem UUID.
4. Enable ownership and prepare the empty directory as the account that runs `spookd`. These examples assume the default installation with the current operator as service user. If a different account runs the service, use that account as owner. Confirm each mount and UUID before creating its directory.

```sh
diskutil info /Volumes/SpookA
diskutil info /Volumes/SpookB
df -h /Volumes/SpookA /Volumes/SpookB
```

On the two **new, verified mounts only**, run the following once.

```sh
sudo diskutil enableOwnership /Volumes/SpookA
sudo diskutil enableOwnership /Volumes/SpookB
sudo install -d -m 700 -o "$(id -un)" /Volumes/SpookA/Spooktacular
sudo install -d -m 700 -o "$(id -un)" /Volumes/SpookB/Spooktacular
```

After each remount, check `diskutil info` again. If ownership is disabled, verify the device ID and enable ownership on that mount before continuing. A volume mounted with `noowners` is rejected even when it has the correct UUID.

The service checks mount paths, APFS UUIDs, ownership and permissions. It has no AWS credentials or EBS ID lookup. It never formats or detaches AWS devices. Separate filesystems on a single EBS volume do not provide independent EBS backups.

## Check service access

Check both prepared directories as the registered operator. These read-only checks run in the service and can trigger a host privacy prompt. If a check times out, resolve any pending prompt before retrying.

```sh
spook doctor --storage /Volumes/SpookA
spook doctor --storage /Volumes/SpookB
```

On 0.8.2 or later, repeat with `--json`. Compare the volume UUID and service UID to your inventory. A new mount should have no registration at that path. Once a guest is registered, check for a matching UUID. Confirm that a folder with the wrong owner or mode on a disposable fixture fails before enumeration. Avoid changing a guest’s real directory. A denied listing after folder validation should fail the read check. Record any timeout separately.

On an idle host with a stopped, persistent library VM, substitute its name for `dev` and keep the preview flag. Use existing, empty working directories prepared above.

```sh
spook --dry-run storage move dev --storage /Volumes/SpookA
spook --dry-run storage move dev --storage /Volumes/SpookB
```

The move preview fails if the private folder is missing or inaccessible. Only a real operation tests writing. `create --dry-run` runs on the client. If a preview fails, stop and review the [TCC diagnostic steps](../Guides/AWS.md#diagnose-tcc-and-full-disk-access-on-macos). If there is no suitable source VM, skip the previews and test the first disposable installation before proceeding to the second. Never disable SIP or modify the privacy database.

## Test without changing privacy settings

A successful SSH session can read a directory that the service cannot open. [Apple describes implicit access to files an app creates on removable volumes](https://developer.apple.com/documentation/bundleresources/information-property-list/nsremovablevolumesusagedescription). Verify creation, enumeration, reopening after restart and access to a restored copy independently. Do not assume that creating a folder resolves a privacy denial.

Use a disposable test host with no pre-existing grant for the app, the signed package, the normal service account and SIP enabled. Record the host OS build, version, mount flags, volume IDs and existing management policy. Do not reset TCC. Use independent, empty test volumes. Preserve the original failed mounts and any existing data.

1. **Control.** Install a disposable guest in the default root EBS library. Verify login and a clean stop. Use this guest for the read-only move preview on a prepared mount.
2. **Prepared directory.** Follow the preparation steps above on a blank test volume. Check the preview and record the first failed operation. If permitted, attempt a disposable create. Record daemon logs separately from SSH access.
3. **Service-created directory.** On another verified blank APFS mount with ownership enabled, omit only the directory creation step. The service account must already be allowed to create a directory at the mount root. If it lacks ordinary write permission, record that separately and stop this case. Keep normal ownership checks. Do not broaden permissions. For a new mount named `SpookTest` and an unused VM name, run `spook create qa-new --storage /Volumes/SpookTest`. Only an actual create can make the missing `Spooktacular` folder. Expect a read check on a missing directory to fail.
4. **Persistence.** If creation succeeds, boot the VM, verify a file hash, stop cleanly, then repeat after remount and a planned host restart. Run the recovery test below on a separate restored volume. A successful first write is insufficient for recovery.
5. **Shared library.** On a separate fresh host or empty test library, check the `storage.path` preview in the [AWS guide](../Guides/AWS.md). If approved for a disposable test, select the library and verify image pull, guest creation and restart. Never empty an existing library for this test.

Record success, failure or untested for each operation. If macOS denies access, stop that case and retain the root EBS baseline. Any test with a privacy grant belongs in a separate run and cannot demonstrate zero-grant operation.

## Run both guests

Use fresh prepared volumes and install guests sequentially. Supply your public key during creation. Set a guest password for each VM at first boot. Wait for Remote Login and independently verify each host fingerprint before accepting it in your own SSH client.

```sh
spook image pull
spook create qa-a --storage /Volumes/SpookA --user developer --ssh-key ~/.ssh/id_ed25519.pub --offline-keys
spook create qa-b --storage /Volumes/SpookB --user developer --ssh-key ~/.ssh/id_ed25519.pub --offline-keys
spook inspect qa-a
spook inspect qa-b
spook run qa-a
spook run qa-b
spook ps
spook system df
ssh "developer@$(spook ip qa-a)" 'uuidgen > "$HOME/storage-marker" && shasum -a 256 "$HOME/storage-marker"'
ssh "developer@$(spook ip qa-b)" 'uuidgen > "$HOME/storage-marker" && shasum -a 256 "$HOME/storage-marker"'
```

Save both hashes and the output of `ssh "developer@$(spook ip qa-a)" ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub` outside the guests. In another terminal, keep checking B while working on A.

```sh
while ssh "developer@$(spook ip qa-b)" 'shasum -a 256 "$HOME/storage-marker"'; do sleep 5; done
```

## Prove isolation and recover A

1. Drain A and run `spook stop qa-a`. Confirm it is stopped in `spook ps -a`. If macOS needs confirmation, shut down inside the guest and verify the state before continuing.
2. Run `spook snapshot create qa-a checkpoint` and `spook disk inspect qa-a`. Unmount A with `diskutil unmount /Volumes/SpookA`. Stop on a busy-volume error. Keep the registration for this outage test.
3. On 0.8.2 or later, `spook doctor --storage /Volumes/SpookA` must fail at the mount and exit 3. Confirm `spook ps -a` shows A as unavailable and B running. `spook run qa-a` must fail without creating any directory. Confirm B's hash stays constant. Repeat with B offline later. A host reboot with one disk absent is a separate test with both VMs stopped.
4. With A unmounted, create a [single-volume EBS snapshot](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-creating-snapshot.html) using the verified EBS ID. Wait for completion, record its ID and confirm KMS access. Run `spook storage detach qa-a --yes` to remove the local registration. [Detach the original volume in AWS](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-detaching-volume.html) and retain it offline for rollback.
5. Restore the snapshot to a new volume in the test host's Availability Zone. Attach and mount it. Verify the new EBS ID, mount, ownership and private folder. Keep the original offline. Never run two copies of the same VM identity. If using another Mac, confirm the same service UID, trusted SSH credentials, supported hardware model, available resources and a free matching subnet.
6. Validate, register and start the recovered guest. Adjust the mount if necessary. Compare the original VM identity, SSH fingerprint and file hash, then confirm that B remained available.

```sh
spook --dry-run storage attach qa-a --storage /Volumes/SpookA
spook storage attach qa-a --storage /Volumes/SpookA
spook inspect qa-a
spook snapshot list qa-a
spook run qa-a
ssh "developer@$(spook ip qa-a)" 'shasum -a 256 "$HOME/storage-marker"'
```

After a clean shutdown and unmount, also test an unrelated mounted APFS volume at the registered path while the expected volume is offline. The UUID mismatch must block startup. On 0.8.2 or later the storage check must show the current and expected UUIDs and stop before opening the folder. After restoring the correct disk, [test unattended recovery](EC2Retest.md#check-unattended-recovery). Repeat recovery on a compatible replacement host with a fresh registry. Record boot times and throughput with one guest and both guests active.

When finished, stop both guests cleanly. Reconcile attachments through the infrastructure stack that manages them. Review retained originals, restored volumes and snapshots for charges. Remove only disposable resources after confirming recovery and retention requirements.

## Move an existing VM instead

Use a stopped, persistent VM in the primary library and a separate mount with a prepared, empty `Spooktacular` directory. The first command validates the source and destination without writing. A full copy can take time. Local snapshots can require additional space across filesystems.

```sh
spook --dry-run storage move dev --storage /Volumes/SpookA
spook storage move dev --storage /Volumes/SpookA --yes
spook inspect dev
spook snapshot list dev
```

Save the hidden original paths printed after success. They consume host space until you verify the new VM and deliberately remove the backups. Never register those copies alongside the migrated guest. A local snapshot is on the same volume and cannot recover a lost EBS disk.

- `spook storage detach NAME --yes` removes the host registration and preserves the guest. To reconnect, use the original name with `spook storage attach NAME --storage /Volumes/NAME`. Only attach trusted volumes.
- **`spook rm NAME --yes` deletes the VM and its local snapshots.** It leaves the EBS device attached. Manage its retention separately.
- Named data disks from `--volume`, directories from `--share`, host SSH keys and host trust records require separate handling. Keep these out of the initial single-volume recovery test. A cross-volume template makes a full local copy. Dedicated storage does not support ephemeral guests.

## Reproduce the local storage tests

On a development Mac, mount two new disposable APFS disk images with ownership enabled and at least 1 GiB free each. Name them `SpookTestA-SUFFIX` and `SpookTestB-SUFFIX` with the same unique suffix. The test creates and removes its own `Spooktacular` directories. It refuses preexisting directories.

Run `SPOOK_TEST_DISKS=SUFFIX swift test --filter independentAPFSVolumes`. For the additional platform check, set `SPOOK_TEST_MAC_MODEL` to the path of a supported, serialized `VZMacHardwareModel` file. The test generates a fresh Mac identifier, auxiliary storage and blank ASIF disk. It uses a simulated runtime and never boots an OS.
