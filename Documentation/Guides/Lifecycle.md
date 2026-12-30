# Stop and restart a guest safely

A guest can receive a shutdown request and keep running. Check for `stopped` before taking a snapshot or moving the disk.

## Cancel an installation

Closing the terminal leaves an installation running in the service. Run `spook install cancel build` as the registered operator in a second terminal. Substitute the exact name used for `create`. This requests cancellation of a macOS install or a Linux image import. The service keeps the installation slot until it finishes cleanup. Check `spook logs build` and `spook ps -a` before retrying. Template clones, storage moves, standalone image pulls and completed VMs are outside this command's scope.

The service checks the VM destination and, for automatic restore image retrieval, the image cache and temporary filesystem. At 1 GiB or less free it requests cancellation. This is an emergency stop threshold. Plan for the restore image, expanding VM disk and other writes before starting. A rapid burst of writes can still exhaust free space between checks.

## Release a slot without quitting applications

**Use disk suspend only on disposable test guests.** Follow the [isolated suspend checklist](../Testing/EC2Retest.md#test-disk-suspend-on-a-disposable-guest). If the virtualization process exits unexpectedly during a save, unsaved work can be lost. Use `spook pause` for a short break on a running host. To free a slot safely, save your work, shut down the guest and confirm it stopped.

With the updated service and CLI, run `spook inspect dev` on a running macOS guest. Read `saveRestoreConfigurationSupported` without pausing the VM. A false result prevents suspend before the guest pauses. A true result only confirms that Apple accepts the configuration. An absent field means there is no result, including on v0.11.0.

Spooktacular can save the memory of a running, persistent macOS VM on its original Mac. Use the default local library, shared or disabled networking, and no additional volumes or shares. Leave enough free space for guest memory and protect the library like a credentials store.

```sh
spook suspend dev
spook ps -a
spook resume dev
```

Look for `suspended` before reusing the slot. `spook pause` keeps memory and the slot reserved. A snapshot captures disks after shutdown. Restore with the same VM configuration, Mac and service account. [Apple ties saved state to the host and user](https://developer.apple.com/videos/play/wwdc2023/10007/?time=153). Resume and shut down before moving, changing networking, capturing a template or updating macOS.

Apple can reject a saved state after a host update. Check the error and restore the original conditions first. Only if you accept losing unsaved work, run `spook suspend dev --discard` and cold boot with `spook run dev`.

## Request a native shutdown

Run `spook stop dev`. The service checks whether the VM can receive a request and calls `GuestRuntime.requestStop()`. The framework can accept the request while macOS is still running. The CLI polls for up to 120 seconds. If the wait expires, the guest can still shut down later. Recheck state before issuing another command.

![A submitted request may lead to a guest confirmation prompt. The daemon records stopped only after the guest callback. A timeout leaves the VM alone.](../Assets/shutdown.svg)

A running guest can wait at a confirmation dialog, even at the login window. If the CLI times out, check the guest and inspect the host's event journal.

```shell
spook ps -a
spook logs dev --since 10m
```

A `stop submitted` event records the request. A `runtime stopped` event records a stop. When available, the guest callback reaches `Manager.guestDidStop(_:)`. An abnormal stop follows the error delegate path instead.

## Choose an explicit alternative

- `spook pause dev` retains the execution state in memory and occupies an active guest slot. Use `spook resume dev` before requesting shutdown.
- `spook restart dev` stops a persistent guest and boots it again. A successful restart confirms VM startup. Verify workload readiness separately.
- `spook stop dev --force` cuts power immediately and can lose data. Use it only when you accept that risk.

## Pause scheduling during maintenance

In [Desktop](Desktop.md), pausing scheduling on a Mac blocks new assignments. Existing guests continue running. This differs from `spook pause`, which suspends one VM. Before maintenance, check active jobs and `spook ps -a` on the host. Disconnecting the connector leaves the daemon and its guests running.

## Shut down from CI

Drain the job before requesting shutdown. If a desktop prompt could block the request, have your guest workflow initiate an orderly shutdown after reporting its result. Monitor `spook ps -a` from the host. Check the final state before retrying or detaching storage. A normal shutdown removes an ephemeral guest and its snapshots. Export artifacts and the job result before shutdown. For a persistent VM, [take a snapshot](Storage.md) only once the guest has stopped.
