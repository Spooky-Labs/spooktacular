# Test independent VM storage on EC2 Mac

This feature is unreleased. Use a signed build containing the new CLI and service together. Run `spook create --help`, `spook storage --help`, `spook service status`, `spook doctor` and `spook ps -a` before starting. Use two disposable VM names on an idle test Mac. Leave any existing guests alone.

## Prepare the Mac

Use an Apple silicon EC2 Mac running macOS 27 or later. Leave the primary library, registry, cached IPSW and templates on the root disk. Allow enough space there for the download. Each additional volume holds one persistent VM under `Spooktacular/machine`, including its boot image, overlays, configuration, machine identifier, hardware model and auxiliary storage. Local snapshots live beside it under `Spooktacular/snapshots`.

1. [Attach two encrypted EBS volumes](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-attaching-volume.html) to the Mac instance in its Availability Zone. For this test, start with two empty 100 GiB gp3 volumes for the default 64 GiB guest disks. Allow additional space for snapshot writes and full copies. Verify [DeleteOnTermination](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/preserving-volumes-on-termination.html) is false for persistent data. Retained EBS volumes and snapshots incur charges.
2. Attach one at a time. Compare the AWS attachment inventory, `diskutil list` before and after, and `diskutil info` for each identified device. The root disk is also external. Disk numbers can change. Stop if you cannot verify which device belongs to which EBS ID.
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

## Run both guests

Install sequentially. Use an existing SSH key pair on a trusted test network. Record the two `storageUUID` values and each `machine.instanceID` from inspect. Compare the UUIDs with the host inventory. They must be distinct.

```sh
spook image pull
spook create qa-a --storage /Volumes/SpookA
spook create qa-b --storage /Volumes/SpookB
spook inspect qa-a
spook inspect qa-b
spook run qa-a --ssh-key ~/.ssh/id_ed25519.pub --wait
spook run qa-b --ssh-key ~/.ssh/id_ed25519.pub --wait
spook ps
spook system df
spook exec qa-a --shell 'uuidgen > "$HOME/storage-marker" && shasum -a 256 "$HOME/storage-marker"'
spook exec qa-b --shell 'uuidgen > "$HOME/storage-marker" && shasum -a 256 "$HOME/storage-marker"'
```

Save both hashes outside the guests. In another terminal, keep checking B while working on A.

```sh
while spook exec qa-b --shell 'shasum -a 256 "$HOME/storage-marker"'; do sleep 5; done
```

## Prove isolation and recover A

1. Drain A and run `spook stop qa-a --ssh`. Supply its guest administrator password when prompted. Wait for `spook ps -a` to show **stopped**. Abort if shutdown fails. Never force power off for a backup.
2. Run `spook snapshot create qa-a checkpoint` and `spook disk inspect qa-a`. Unmount A with `diskutil unmount /Volumes/SpookA`. Stop on a busy-volume error. Keep the registration for this outage test.
3. Confirm `spook ps -a` shows A as unavailable and B running. `spook run qa-a` must fail without creating any directory. Confirm B's hash stays constant. Repeat with B offline later. A host reboot with one disk absent is a separate test with both VMs stopped.
4. With A unmounted, create a [single-volume EBS snapshot](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-creating-snapshot.html) using the verified EBS ID. Wait for completion, record its ID and confirm KMS access. Run `spook storage detach qa-a --yes` to remove the local registration. [Detach the original volume in AWS](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-detaching-volume.html) and retain it offline for rollback.
5. Restore the snapshot to a new volume in the test host's Availability Zone. Attach and mount it. Verify the new EBS ID, mount, ownership and private folder. Keep the original offline. Never run two copies of the same VM identity. If using another Mac, confirm the same service UID, trusted SSH credentials, supported hardware model, available resources and a free matching subnet.
6. Validate, register and start the recovered guest. Adjust the mount if necessary. Compare the original VM identity, SSH fingerprint and file hash, then confirm that B remained available.

```sh
spook --dry-run storage attach qa-a --storage /Volumes/SpookA
spook storage attach qa-a --storage /Volumes/SpookA
spook inspect qa-a
spook snapshot list qa-a
spook run qa-a --wait
spook exec qa-a --shell 'shasum -a 256 "$HOME/storage-marker"'
```

Also test an unrelated mounted APFS volume at the registered path while the expected volume is offline. The UUID mismatch must block startup. Repeat recovery on a compatible replacement host with a fresh registry. Record boot times and throughput with one guest and both guests active.

## Move an existing VM instead

Use a stopped, persistent VM in the primary library and a separate empty mount. The first command validates the source and destination without writing. A full copy can take time. Local snapshots can require additional space across filesystems.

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
