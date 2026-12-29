# Launch a group of VMs

Use one YAML or TOML file to request disposable VMs across a pool of Macs. Each count applies to the whole pool. Start with one VM and check its placement before increasing the count.

## Decide what each Mac may run

A **VM template** is a local disk and configuration. A **launch profile** gives the connector permission to clone a specific template. A **launch template** is the file you edit in Desktop to request VMs from those profiles.

[Enroll a test Mac](Server.md), enable an operator token and [connect Desktop](Desktop.md). On each eligible Mac, prepare a stopped [macOS template](Storage.md) captured before first boot or a prepared [ARM64 Linux template](Linux.md). If the image comes from an [OCI registry](Registry.md#use-the-image-in-a-server-launch-profile), pull the approved digest on each Mac first. The server never downloads the image for you.

For a new local macOS source, use unused names and leave the seed unbooted. Record the seed’s `machine.instanceID`.

```sh
spook create seed --disk 64G
spook inspect seed --json
spook template create pristine --from seed
```

On each Mac, merge the following entry into the operator’s `~/.spook-server/profiles.json`. Replace the example UUID with the source instance on **that Mac**. For an imported image use the pull’s `template` and `instanceID`. Keep the profile name, OS and disk capacity consistent across the pool. Restart the connector while idle and verify that the profile appears in Desktop.

```json
{
  "mac-ci": {
    "kind": "launch",
    "source": "pristine",
    "instance": "00000000-0000-4000-8000-000000000001",
    "os": "macos",
    "diskGiB": 64
  }
}
```

## Write the request

Choose your server under **Launch Templates**. To narrow the pool, use **Macs → Select**, choose the hosts and select **Launch VMs**. Edit the example or use **Choose File** to replace the editor contents. Changing the format changes the parser and keeps the text. Use **Copy Template** to preserve edits. The original file stays unchanged.

These two files request the same VM. Use one format at a time.

```yaml
name: smoke
machines:
  - os: macos
    profile: mac-ci
    count: 1
    vcpus: 4
    memory_gib: 8
    disk_gib: 64
```

```toml
name = "smoke"

[[machines]]
os = "macos"
profile = "mac-ci"
count = 1
vcpus = 4
memory_gib = 8
disk_gib = 64
```

Use one UTF-8 document up to 256 KiB. The total count must be 1–256. Add another entry for Linux with `os: linux` and a matching profile. Use whole numbers. Each macOS VM needs at least two vCPUs and 4 GiB of RAM. Linux needs at least one vCPU and 1 GiB. The image can require more. Match `disk_gib` to the template’s exact virtual disk capacity.

## Review placement

Choose **Preview Launch**. The current text, including scripts, goes to the server. Remove credentials first. Check the Mac, profile and resources for each VM. A preview reserves nothing.

1. Server considers only selected, connected Macs with scheduling enabled, matching profiles, command capacity and reports less than 15 seconds old. It subtracts active and reserved resources, keeps 2 GiB of RAM for the host and budgets the full disk size for each new VM.
2. Server places macOS requests first. A Mac needs a free macOS slot and fewer than two active or reserved VMs **including Linux**. A Mac with one VM takes priority over an empty Mac. Ties rotate by host ID. Only accepted launches advance the rotation.
3. Linux guests can use remaining capacity even on a Mac with two macOS guests. Busy Macs take priority, then the tightest remaining fit by memory, CPU and disk. Server keeps file order within each OS and never moves existing VMs.

If a group cannot fit, no starts are queued. Try a smaller count, a wider pool or put the most restrictive profile first within its OS.

## Confirm and follow the launch

Choose **Launch** after checking the plan. If placement or a profile changed, preview again. Server reserves the whole group before dispatch. Each VM boots independently. One failed boot leaves successful guests running.

Keep the review open to follow progress. If the connection drops, search **Virtual Machines** for the request ID. **Retry Same Request** preserves that ID and the reviewed plan. A new preview creates a separate request. Collect results before stopping a disposable guest. Stopping it removes its local data.

## Add a guest script

The optional `user_data` field holds up to 64 KiB of Bash per entry. This requires an approved profile with `allowUserData` enabled, a prepared guest and the same account for the service and operator. Only enable it for trusted operators. Every operator on that server can submit code to an enabled profile.

The connector presents `user-data.sh` on a read-only VirtioFS share tagged `spook`. Prepare a dedicated template with a trusted startup script before enabling payloads. A stock guest will not run a file just because it appears on the share.

- **macOS**. Install a fixed [first-boot script](GuestAccess.md) on the unbooted seed. Have it wait for the shared volume under `/Volumes` with a timeout. Validate the source and open the regular file without following symlinks. Drop privileges to the guest user before running the payload with Bash. Capture the template before first boot.
- **Linux**. Include VirtioFS support, Bash and a dedicated non-root user in the disk. Use a boot service to mount the `spook` share read-only with `nosuid,nodev,noexec` at a private mount point. Pass the validated script to Bash running as the guest user. This service can run again on reboot. Make the script safe to repeat.

Test first with a script that writes a marker inside a disposable guest. A running VM says nothing about the script’s outcome. Have the guest report completion separately.
