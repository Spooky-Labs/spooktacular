# Choose a snapshot or a template

Keep a rollback point for one machine or create an independent guest from a stopped baseline.

## Before taking a copy

Verify the source is stopped with `spook ps -a`. Copies capture the boot disk and configuration. They exclude live memory, named data disks and shared host directories. `spook system df` lists accessible dedicated storage, but its free-space figure refers to the primary library. Check each separate mount with `df -h`. APFS clones can share physical blocks initially and consume more space as writes diverge.

Capture a clean macOS template before boot and before staging scripts or keys. Add `--user-data` or `--offline-keys` when creating each clone. Spooktacular refuses template capture for a guest created with offline keys. A snapshot can bring back a revoked key or an unclaimed setup script. Check access and script state when restoring.

## Roll back one guest

```shell
spook snapshot create dev baseline
spook snapshot list dev
```

Use the snapshot as a checkpoint before changing a development environment. To roll back, stop the guest, save any later work elsewhere, then run `spook snapshot restore dev baseline --yes`.

For a two-guest restore on EC2 Mac, follow [One disk per guest](IndependentStorage.md).

Restore replaces the current disk, configuration, and platform files. Changes made since the snapshot are lost.

## Create an independent guest

Use a new, unbooted seed so the clone can have its own first-boot account, script and keys. Leave `seed` stopped.

```shell
spook create seed
spook template create base --from seed
spook create test --from base
spook disk inspect test
spook network list
```

A clone gets a new machine identity, MAC address and subnet. For disposable jobs, add `--ephemeral` to `spook create test --from base`. Review [Stop and restart a guest safely](Lifecycle.md) before stopping one. A provisioned disk may already contain accounts, credentials, and SSH host keys. Use an unprovisioned template when different operators need separate identities. Removing the template later does not delete existing clones.

![The stopped template branches into two separate disk stacks. Only each clone’s top overlay receives writes.](../docs/assets/layers.svg)

Each clone has its own copy of the template files. Later writes go to the clone’s top overlay. The daemon uses [Disks](Virtualization.md) for APFS cloning and disk overlays. It permits up to eight overlay layers. Start from a shallower template if you reach that limit. `LibraryLocation` checks that a registered storage volume is still mounted before the daemon uses it.

## Keep one guest on a dedicated volume

Choose a mounted APFS volume with a separate storage directory as described in [One disk per guest](IndependentStorage.md). To place a **new** persistent guest there, use `spook create dev --storage /Volumes/Dev` with an unused name. For an **existing** stopped, persistent library VM, preview `spook --dry-run storage move dev --storage /Volumes/Dev` and follow the [migration checklist](../docs/ec2-storage.md#move-an-existing-vm-instead). Check available space there with `df -h /Volumes/Dev`. Its boot disk, overlays, platform identity and snapshots travel together. Templates, named data disks, shared folders and SSH trust remain on the host. Copying between volumes can take time and consume extra space.

`GuestStorage` associates a registered guest with an expected mount point and filesystem UUID. If the mount is missing, `spook ps -a` reports the stopped guest as unavailable and reserves its network. Restore the original mount to resume. To move a stopped guest to a different host, run `spook storage detach dev --yes`, unmount and transfer its volume, then run `spook storage attach dev --storage /Volumes/Dev` on the destination. Only attach trusted volumes. Verify the host supports the original hardware model.

`spook rm dev --yes` deletes the VM and its local snapshots. Use storage detach to preserve them.
