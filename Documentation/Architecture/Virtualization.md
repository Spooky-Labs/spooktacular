# Virtualization on Apple Silicon

A running guest needs a compatible platform, its own disk stack and a network reservation. Follow the files that assemble those pieces.

## Assemble the machine

[Hardware](../../Sources/Daemon/Virtualization/Hardware.swift) builds the VM configuration. A fresh macOS installation uses [restore images](../../Sources/Daemon/Virtualization/RestoreImages.swift) and the [installer](../../Sources/Daemon/Virtualization/Hardware+Installation.swift). A template clone starts with a copy of an existing disk stack and receives its own machine identity.

## Attach a disk stack

![Two clones each keep a local copy of the base and write to their own top layer.](../Assets/layers.svg)

[Disks](../../Sources/Daemon/Virtualization/Disks.swift) opens inherited layers read-only and appends a writable overlay for the clone. The guest sees one logical boot disk. Its files remain usable if the original template is removed. Inspect the [snapshot and template workflow](../Guides/Storage.md) before modifying storage.

## Reserve an address

[Network](../../Sources/Daemon/Virtualization/Network.swift) accounts for routes already in use and stored reservations. A stopped VM still has a reservation. [Network tests](../../Tests/Daemon/NetworkTests.swift) cover allocation without requiring a live guest.

## Observe shutdown

[Runtime](../../Sources/Daemon/Virtualization/Runtime.swift) handles VM operations. Follow the [guest session](../../Sources/Daemon/Virtualization/GuestSession.swift) and [manager](Manager.md) for completion. Apple’s [virtual machine delegate](https://developer.apple.com/documentation/virtualization/vzvirtualmachinedelegate) distinguishes a guest shutdown from a stop caused by an error.
