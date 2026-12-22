# One disk per guest

Restore a build VM without stopping the development VM beside it.

On EC2 Mac, start with [Deploy on AWS EC2 Mac](AWS.md). Confirm that the signed service can access each volume and test recovery with disposable guests before storing production data.

On an EC2 Mac, follow the [volume preparation checklist](../Testing/EC2Storage.md#prepare-the-mac) to attach two EBS volumes to the host. Format each new, empty volume as APFS. Spooktacular stores the guest’s boot image and its Mac identity together on that filesystem. The operator controls EBS attachment, encryption and retention.

## Check the mount points

Use `diskutil info /Volumes/SpookA` and `diskutil info /Volumes/SpookB`. Match both filesystem UUIDs to your inventory and check that ownership is enabled. The service account needs a private `Spooktacular` directory with mode `700` on each volume.

A restored disk can have the same filesystem UUID as the original. Verify the EBS volume ID separately and keep the original offline during recovery.

Check read access from the service before starting long installs. Both checks require existing directories. Successful reads still leave write access untested.

```sh
spook doctor --storage /Volumes/SpookA
spook doctor --storage /Volumes/SpookB
```

With 0.8.2 or later, check the APFS UUID in `Volume identity`. Before placement the path has no registration. After placement, a different UUID stops the check before the service opens the folder. `Private Spooktacular folder` verifies the service UID and mode. `Dedicated storage read access` confirms that `spookd` listed the directory. The check never creates a missing folder.

## Place two guests

Run these commands on the host. Choose unused VM names and empty working directories. [Prepare a public key](GuestAccess.md) and make sure the operator can authorize the offline writer.

```shell
spook create dev --storage /Volumes/SpookA --user developer --ssh-key ~/.ssh/id_ed25519.pub --offline-keys
spook create build --storage /Volumes/SpookB --user developer --ssh-key ~/.ssh/id_ed25519.pub --offline-keys
spook inspect dev
spook inspect build
```

Compare the top-level `storageMount` and `storageUUID` fields for the two guests. If a mount disappears while its guest is stopped, `spook ps -a` shows that guest as unavailable. Its name and subnet stay reserved. The service won’t start a replacement on the host disk.

## Record a baseline

Set the guest passwords at first boot. Wait for Remote Login and verify each guest fingerprint through a trusted channel before accepting it. Use your own SSH client for the marker and identity checks.

```shell
spook run dev
spook run build
ssh "developer@$(spook ip dev)" sw_vers
ssh "developer@$(spook ip build)" 'uuidgen > "$HOME/storage-marker" && shasum -a 256 "$HOME/storage-marker"'
ssh "developer@$(spook ip build)" ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
```

Save the hash, fingerprint and `machine.instanceID` from `spook inspect build` outside the guest. Keep `dev` running and repeat its `sw_vers` check throughout recovery.

## Recover a stopped VM

Stop **build** cleanly using [Stop and restart a guest safely](Lifecycle.md) and confirm its state with `spook ps -a`. Unmount `/Volumes/SpookB` and stop if it is busy. Take an [EBS snapshot](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-creating-snapshot.html) of the verified build volume and wait for completion. Remove the host registration while preserving the files.

```shell
spook storage detach build --yes
```

Detach the original EBS volume from the host and keep it offline. Restore the snapshot to a new volume in the same Availability Zone. Attach it, confirm its new EBS ID and recheck the mount, UUID, ownership and permissions. Use the original VM name and the restored mount path. Proceed only if the preview succeeds.

```shell
spook --dry-run storage attach build --storage /Volumes/SpookB
spook storage attach build --storage /Volumes/SpookB
spook inspect build
spook run build
ssh "developer@$(spook ip build)" ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
ssh "developer@$(spook ip build)" 'shasum -a 256 "$HOME/storage-marker"'
```

Check the machine identifier, SSH host key and a known file hash from before the restore. Never start both copies. Use the [EC2 recovery checklist](../Testing/EC2Storage.md) for the full test.

## What travels with the disk

The boot disk, overlays, platform files, configuration and local snapshots travel together. Host shares, host-side SSH keys and trust records, and data disks attached with `--volume` need their own recovery plan.

`spook rm build --yes` deletes the guest and its local snapshots. Use `storage detach` to preserve them.
