# One disk per guest

Restore a build VM without stopping the development VM beside it.

## Overview

> Important: On EC2 Mac, start with <doc:AWS>. In a v0.5.0 headless test, macOS denied the service access to the additional mounts. These steps describe the intended workflow once the service has access. Recovery on EBS still needs validation.

On an EC2 Mac, attach two EBS volumes to the host. Format each new, empty volume as APFS. Spooktacular stores the guest’s boot image and its Mac identity together on that filesystem. The operator controls EBS attachment, encryption and retention.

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

### Recover a stopped VM

First stop the guest and confirm its state with `spook ps -a`. Follow <doc:Lifecycle> if shutdown needs attention. To remove the host registration and keep the files, run the following.

```shell
spook storage detach build --yes
```

Unmount the filesystem before detaching its EBS volume. After mounting the verified replacement on a compatible host, preview the registration. Use the original VM name.

```shell
spook --dry-run storage attach build --storage /Volumes/SpookB
spook storage attach build --storage /Volumes/SpookB
spook run build --wait
```

Check the machine identifier, SSH host key and a known file hash from before the restore. Never start both copies. Use the [EC2 recovery checklist](https://github.com/Spooky-Labs/spooktacular/blob/main/docs/ec2-storage.md) for the full test.

### What travels with the disk

The boot disk, overlays, platform files, configuration and local snapshots travel together. Host shares, SSH credentials and data disks attached with `--volume` need their own recovery plan.

> Warning: `spook rm build --yes` deletes the guest and its local snapshots. Use `storage detach` to preserve them.
