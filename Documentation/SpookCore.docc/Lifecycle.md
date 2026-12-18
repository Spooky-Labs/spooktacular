# Stop and restart a guest safely

A guest can receive a shutdown request and keep running. Check for `stopped` before taking a snapshot or moving the disk.

## Overview

### Request a native shutdown

Run `spook stop dev`. The service checks whether the VM can receive a request and calls ``GuestRuntime/requestStop()``. The operation can return while macOS is still running. The CLI polls for up to 120 seconds.

@Image(source: "Shutdown.png", alt: "A submitted request may lead to a guest confirmation prompt. The daemon records stopped only after the guest callback. A timeout leaves the VM alone.")

A running guest can wait at a confirmation dialog, even at the login window. If the CLI times out, check the guest and inspect the host's event journal.

```shell
spook ps -a
spook logs dev --since 10m
```

A `stop submitted` event records the request. A `runtime stopped` event records a stop. When available, the guest callback reaches ``Manager/guestDidStop(_:)``. An abnormal stop follows the error delegate path instead.

### Choose an explicit alternative

- `spook pause dev` retains the execution state in memory and occupies an active guest slot. Use `spook resume dev` before requesting shutdown.
- `spook stop dev --ssh` asks macOS to shut down from inside the guest. It requires SSH access and can prompt for a sudo password.
- `spook restart dev --wait` waits for the stop and then boots the VM. The wait flag checks SSH readiness on the new boot. A stop timeout prevents the restart.

### Shut down from CI

With an existing trusted SSH host key and working key-based login, pipe the guest administrator password from your secret provider. The password goes to sudo over SSH. The native shutdown path remains independent of SSH.

    security find-generic-password -s spook-ci -w | spook stop dev --ssh --password-stdin

For a running persistent guest use restart with the same flags and --wait to reboot. A failed authentication never triggers a power cut.

> Warning: `spook stop dev --force` immediately cuts virtual power. Unsaved changes can be lost. A timeout never selects this option automatically.

If the VM is ephemeral, stopping it removes the machine and its snapshots. Copy out any files you need before stopping it.
