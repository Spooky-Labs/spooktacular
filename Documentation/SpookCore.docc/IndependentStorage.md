# One disk per guest

Restore a build VM without stopping the development VM beside it.

## Overview

> Important: On EC2 Mac, start with <doc:AWS>. In a v0.5.0 headless test, macOS denied the service access to the additional mounts. These steps describe the intended workflow once the service has access. Recovery on EBS still needs validation.

On an EC2 Mac, follow the [volume preparation checklist](https://github.com/Spooky-Labs/spooktacular/blob/main/docs/ec2-storage.md#prepare-the-mac) to attach two EBS volumes to the host. Format each new, empty volume as APFS. Spooktacular stores the guest’s boot image and its Mac identity together on that filesystem. The operator controls EBS attachment, encryption and retention.

### Check the mount points

Use `diskutil info /Volumes/SpookA` and `diskutil info /Volumes/SpookB`. Match both filesystem UUIDs to your inventory and check that ownership is enabled. The service account needs a private `Spooktacular` directory with mode `700` on each volume.

> Important: A restored disk can have the same filesystem UUID as the original. Verify the EBS volume ID separately and keep the original offline during recovery.

### Place two guests

Run these commands on the host. Choose unused VM names and empty working directories.

```shell
spook create dev --storage /Volumes/SpookA
spook create build --storage /Volumes/SpookB
spook inspect dev
spook inspect build
```

Compare `storageMount` and `storageUUID` for the two guests. If a mount disappears while its guest is stopped, `spook ps -a` shows that guest as unavailable. Its name and subnet stay reserved. The service won’t start a replacement on the host disk.

### Record a baseline

Use a trusted network and a key pair available to OpenSSH. Set each guest password when prompted. These commands assume neither guest has booted before. For existing guests, see <doc:GuestAccess>.

```shell
spook run dev --ssh-key ~/.ssh/id_ed25519.pub --wait
spook run build --ssh-key ~/.ssh/id_ed25519.pub --wait
spook exec dev -- sw_vers
spook exec build --shell 'uuidgen > "$HOME/storage-marker" && shasum -a 256 "$HOME/storage-marker"'
spook exec build -- ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
```

Save the hash, fingerprint and `machine.instanceID` from `spook inspect build` outside the guest. Keep `dev` running and repeat its `sw_vers` check throughout recovery.

### Recover a stopped VM

Stop **build** cleanly using <doc:Lifecycle> and confirm its state with `spook ps -a`. Unmount `/Volumes/SpookB` and stop if it is busy. Take an [EBS snapshot](https://docs.aws.amazon.com/ebs/latest/userguide/ebs-creating-snapshot.html) of the verified build volume and wait for completion. Remove the host registration while preserving the files.

```shell
spook storage detach build --yes
```

Detach the original EBS volume from the host and keep it offline. Restore the snapshot to a new volume in the same Availability Zone. Attach it, confirm its new EBS ID and recheck the mount, UUID, ownership and permissions. Use the original VM name and the restored mount path. Proceed only if the preview succeeds.

```shell
spook --dry-run storage attach build --storage /Volumes/SpookB
spook storage attach build --storage /Volumes/SpookB
spook inspect build
spook run build --wait
spook exec build -- ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
spook exec build --shell 'shasum -a 256 "$HOME/storage-marker"'
```

Check the machine identifier, SSH host key and a known file hash from before the restore. Never start both copies. Use the [EC2 recovery checklist](https://github.com/Spooky-Labs/spooktacular/blob/main/docs/ec2-storage.md) for the full test.

### What travels with the disk

The boot disk, overlays, platform files, configuration and local snapshots travel together. Host shares, host-side SSH keys and trust records, and data disks attached with `--volume` need their own recovery plan.

> Warning: `spook rm build --yes` deletes the guest and its local snapshots. Use `storage detach` to preserve them.
