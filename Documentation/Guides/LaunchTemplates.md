# Launch a group of VMs

Use one YAML or TOML file to request disposable VMs across a pool of Macs. Each count applies to the whole pool. Start with one VM and check its placement before increasing the count.

## Select a group of Macs

Desktop lists a profile’s pool when an administrator has reserved Macs for it. Put `pool: tools` and, optionally, `selector: {chip: m4}` directly in a YAML machine entry. In TOML use `pool = "tools"` and `selector = { chip = "m4" }`. All labels must match. The selection in Desktop further narrows the eligible Macs. Leaving `pool` out selects only unpooled hosts.

## Decide what each Mac may run

A **VM template** is a local disk and configuration. A **launch profile** gives the connector permission to clone a specific template. A **launch template** is the file you edit in Desktop to request VMs from those profiles.

[Enroll a test Mac](Server.md), enable an operator token and [connect Desktop](Desktop.md). On each eligible Mac, prepare a stopped [macOS template](Storage.md) captured before first boot or a prepared [ARM64 Linux template](Linux.md). If the image comes from an [OCI registry](Registry.md#use-the-image-in-a-server-launch-profile), pin the approved digest in the Mac’s profile or pull it on each Mac first.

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

## Match the network to the profile

Use Server v0.3.0, Desktop Beta 5 and Spooktacular v0.11.1. Omit `network` for the current shared NAT default. An explicit setting requires a Mac advertising `network-v1` and a matching launch profile. A mismatched profile fails placement. Explicit network settings apply only to `launch` profiles.

For a guest that needs the Mac but no vmnet NAT, add `"networkMode": "host-only"` to the chosen entry in `profiles.json` on each eligible Mac. Restart the connector while idle. In Desktop, put the following inside that machine entry, alongside `profile` and `disk_gib`. Use one format.

```yaml
network:
  mode: host-only
```

```toml
[machines.network]
mode = "host-only"
```

Place the TOML table after all other settings for that machine. Use `shared` for NAT, `host-only` for a link to the Mac or `dual` for both adapters on separate subnets. For `dual`, set `"networkMode": "dual"` in the Mac profile and `mode: dual` in the launch file. Enable DHCP on both adapters in the guest and check the default route. Use `none` only when the guest can run without Ethernet. Hosted runners and jobs that must send results need connectivity.

Review the network mode, group and policy for each guest in the preview. If the Mac administrator changes a profile, reconnect and generate a new preview. The launch document selects a policy by name. Only the Mac administrator defines its permissions.

For a filtered VM, set `"networkMode": "restricted"` and put the [policy object](GuestAccess.md#restrict-a-local-guest) in `networkPolicy` on the Mac. Request `network: {mode: restricted, policy: agent}` in YAML, or set `mode = "restricted"` and `policy = "agent"` under `[machines.network]` in TOML. Reserve a different host port per concurrent service on a Mac. Profiles with a fixed port cannot share it.

For trusted peers, set `"networkMode": "private"` and `"networkGroup": "lab"` in each approved profile. Use `network: {mode: private, group: lab}` in the launch document. Server keeps members of the same group in this request together on one Mac. A managed group reserves up to 16 local leases. Use a separate name from manually created private groups. Other launch requests can land on another Mac and won’t share the same network.

Preview shows the selected group or policy. With network reporting enabled, Desktop shows per-boot counters for restricted guests and links between members of a private group. Listener status only confirms a bound host port. Verify the guest application before sending work.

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
