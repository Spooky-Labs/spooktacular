# Choose a snapshot or a template

Keep a rollback point for one machine or create an independent guest from a stopped baseline.

## Overview

### Before taking a copy

Verify the source is stopped with `spook ps -a`. Copies capture disk and configuration, without live memory or data stored outside the VM library. Check free space with `spook system df`. APFS clones can share physical blocks initially and consume more space as writes diverge.

### Roll back one guest

```shell
spook snapshot create dev baseline
spook snapshot list dev
```

Use the snapshot as a checkpoint before changing a development environment. To roll back, stop the guest, save any later work elsewhere, then run `spook snapshot restore dev baseline --yes`.

> Warning: Restore replaces the current disk, configuration, and platform files. Changes made since the snapshot are lost.

### Create an independent guest

```shell
spook template create base --from dev
spook create test --from base
spook network list
```

A clone gets a new machine identity, MAC, and subnet. A provisioned disk may already contain accounts, credentials, and SSH host keys. Use an unprovisioned template when different operators need separate identities. Removing the template later does not delete existing clones.

The daemon uses ``Disks`` for APFS cloning and disk overlays. It permits up to eight overlay layers. Start from a shallower template if you reach that limit. ``LibraryLocation`` checks that a registered storage volume is still mounted before the daemon uses it.
