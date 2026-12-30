# Spook command reference

Generated from the CLI. See [the manual](../../Installer/Resources/spook.1) for examples and safety notes.

## Global options

```text
  --color <color>         auto, always or never. (default: auto)
  --json                  Machine-readable results.
  -q, --quiet             Suppress progress and success messages.
  -v, --verbose           Show request diagnostics on stderr.
  --no-input              Never ask for interactive input.
  --dry-run               Preview a change without applying it.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook info

```text
OVERVIEW: Show host capabilities and the service status.

USAGE: spook info

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook storage attach

```text
OVERVIEW: Register an existing VM from a trusted APFS volume.

USAGE: spook storage attach <name> --storage <storage>

ARGUMENTS:
  <name>

OPTIONS:
  --storage <storage>     Mount point under /Volumes.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook storage detach

```text
OVERVIEW: Forget a stopped VM without deleting its files or unmounting the disk.

USAGE: spook storage detach <name> [--yes]

ARGUMENTS:
  <name>

OPTIONS:
  --yes
  --version               Show the version.
  -h, --help              Show help information.
```

## spook storage move

```text
OVERVIEW: Move a stopped library VM to a dedicated APFS volume.

USAGE: spook storage move <name> --storage <storage> [--yes]

ARGUMENTS:
  <name>

OPTIONS:
  --storage <storage>     Mount point under /Volumes.
  --yes
  --version               Show the version.
  -h, --help              Show help information.
```

## spook volume create

```text
OVERVIEW: Create an unformatted ASIF disk.

USAGE: spook volume create <name> --size <size>

ARGUMENTS:
  <name>                  Volume name.

OPTIONS:
  --size <size>           Virtual capacity in whole GiB, e.g. 16G.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook volume list

```text
OVERVIEW: Show persistent data volumes.

USAGE: spook volume list

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook volume rm

```text
OVERVIEW: Delete an unused data volume.

USAGE: spook volume rm <name> [--yes]

ARGUMENTS:
  <name>                  Volume name.

OPTIONS:
  --yes                   Confirm deletion.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook disk inspect

```text
OVERVIEW: Validate and list the boot chain of a stopped VM.

USAGE: spook disk inspect <name>

ARGUMENTS:
  <name>                  Stopped VM name.

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook doctor

```text
OVERVIEW: Diagnose the host, service, entitlements and storage.

USAGE: spook doctor [--upgrade] [--storage <storage>]

OPTIONS:
  --upgrade               Check for active guests, pending work and installer maintenance without
                          stopping the service.
  --storage <storage>     Check the APFS mount, volume identity, private folder and service read
                          access.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook service status

```text
OVERVIEW: Check the local daemon.

USAGE: spook service status

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook connect run

```text
OVERVIEW: Maintain a foreground connection until interrupted.

The word run is optional. Without profiles.json this Mac reports inventory only.

USAGE: spook connect run <endpoint> [--directory <directory>]

ARGUMENTS:
  <endpoint>              Server HTTPS origin.

OPTIONS:
  --directory <directory> Private enrollment directory (default ~/.spook-server).
  --version               Show the version.
  -h, --help              Show help information.
```

## spook connect install

```text
OVERVIEW: Start at boot as the registered operator using ~/.spook-server. Requires sudo.

USAGE: spook connect install <endpoint>

ARGUMENTS:
  <endpoint>              Server HTTPS origin.

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook connect status

```text
OVERVIEW: Show startup registration and recent connection activity.

USAGE: spook connect status [--directory <directory>]

OPTIONS:
  --directory <directory> Private enrollment directory (default ~/.spook-server).
  --version               Show the version.
  -h, --help              Show help information.
```

## spook connect uninstall

```text
OVERVIEW: Remove startup registration and keep enrollment files. Requires sudo.

USAGE: spook connect uninstall

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook image pull

```text
OVERVIEW: Cache a registry template, or fetch Apple's latest compatible restore image.

USAGE: spook image pull [<reference>]

ARGUMENTS:
  <reference>             Spooktacular registry image with a tag or sha256 digest. Omit to fetch an
                          IPSW.

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook image push

```text
OVERVIEW: Publish an existing VM template to an OCI registry using ORAS.

USAGE: spook image push <template> <reference> [--allow-prepared]

ARGUMENTS:
  <template>              Local template from spook template list.
  <reference>             Destination with a tag, such as ghcr.io/team/builder:v1.

OPTIONS:
  --allow-prepared        Confirm you checked the guest disk for secrets before publishing a
                          prepared or legacy template.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook image inspect

```text
OVERVIEW: Read an OCI template manifest and config without downloading the disk.

USAGE: spook image inspect <reference>

ARGUMENTS:
  <reference>             Registry image with a tag or sha256 digest.

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook image cache

```text
OVERVIEW: Show local OCI layer count, bytes and cache limit.

USAGE: spook image cache

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook image prune

```text
OVERVIEW: Preview or remove cached OCI layers. Keeps templates, VMs and IPSWs.

USAGE: spook image prune [--older-than-days <older-than-days>] [--yes]

OPTIONS:
  --older-than-days <older-than-days>
                          Only include layers unused for this many days.
  --yes                   Remove the selected layers.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook image list

```text
OVERVIEW: List cached IPSWs.

USAGE: spook image list

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook image rm

```text
OVERVIEW: Remove an unused cached IPSW.

USAGE: spook image rm <image> [--yes]

ARGUMENTS:
  <image>

OPTIONS:
  --yes                   Confirm deletion or replacement.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook network list

```text
OVERVIEW: List network modes, attachments and address reservations.

USAGE: spook network list

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook network set

```text
OVERVIEW: Change a stopped library VM's network.

USAGE: spook network set <name> --network <network> [--network-address <network-address>] [--network-policy <network-policy>] [--network-group <network-group>]

ARGUMENTS:
  <name>                  VM name.

OPTIONS:
  --network <network>     Choose shared, restricted, dual, host-only, private, or none.
  --network-address <network-address>
                          Guest IPv4 reservation.
  --network-policy <network-policy>
                          Host JSON policy for restricted mode.
  --network-group <network-group>
                          Name of a local private network.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook template list

```text
OVERVIEW: List reusable templates.

USAGE: spook template list

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook template create

```text
OVERVIEW: Capture a stopped VM.

USAGE: spook template create <template> --from <from>

ARGUMENTS:
  <template>

OPTIONS:
  --from <from>
  --version               Show the version.
  -h, --help              Show help information.
```

## spook template rm

```text
OVERVIEW: Remove a template.

USAGE: spook template rm <template> [--yes]

ARGUMENTS:
  <template>

OPTIONS:
  --yes                   Confirm deletion or replacement.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook snapshot list

```text
OVERVIEW: List snapshots for one VM.

USAGE: spook snapshot list <name>

ARGUMENTS:
  <name>                  VM name.

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook snapshot create

```text
OVERVIEW: Capture a stopped guest.

USAGE: spook snapshot create <name> <label>

ARGUMENTS:
  <name>                  VM name.
  <label>

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook snapshot restore

```text
OVERVIEW: Replace the current disk and configuration.

USAGE: spook snapshot restore <name> <label> [--yes]

ARGUMENTS:
  <name>                  VM name.
  <label>

OPTIONS:
  --yes                   Confirm deletion or replacement.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook snapshot rm

```text
OVERVIEW: Permanently remove a snapshot.

USAGE: spook snapshot rm <name> <label> [--yes]

ARGUMENTS:
  <name>                  VM name.
  <label>

OPTIONS:
  --yes                   Confirm deletion or replacement.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook config list

```text
OVERVIEW: Print saved settings and defaults.

USAGE: spook config list

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook config set

```text
OVERVIEW: Set defaults.cpus, defaults.memory, defaults.disk, defaults.user, profiles.NAME.KEY or
storage.path.

USAGE: spook config set <key> <value>

ARGUMENTS:
  <key>
  <value>

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook config unset

```text
OVERVIEW: Remove a saved option.

USAGE: spook config unset <key>

ARGUMENTS:
  <key>

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook system df

```text
OVERVIEW: Show logical file sizes and allocated blocks by category.

USAGE: spook system df

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook system prune

```text
OVERVIEW: Preview unused restore images. Supply --yes to remove them.

USAGE: spook system prune [--yes]

OPTIONS:
  --yes                   Confirm deletion or replacement.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook create

```text
OVERVIEW: Create a macOS VM or import an installed Linux disk.

USAGE: spook create [<options>] [<name>]

ARGUMENTS:
  <name>                  VM name. Optional in interactive mode.

OPTIONS:
  --storage <storage>     Dedicated APFS mount under /Volumes.
  --interactive           Choose settings in the terminal.
  --profile <profile>     Named configuration profile.
  --os <os>               macos (default) or linux.
  --user-data <user-data> Stage a first-boot Bash script as guest root (fresh macOS only).
  --image <image>         Installed ARM64 EFI raw disk.
  --from <from>           Local template or registry image with a tag or sha256 digest.
  --if-source-instance <if-source-instance>
                          Require the source VM UUID recorded in the template.
  --full-name <full-name> First administrator's display name.
  --auto-login            Enable graphical automatic login.
  --ipsw <ipsw>           Local macOS restore image.
  --cpus <cpus>           Virtual CPU count.
  --memory <memory>       Memory in GiB, e.g. 8G.
  --disk <disk>           Virtual disk size, e.g. 64G.
  --user <user>           Guest login name.
  --ssh-key <ssh-key>     Public key file for --offline-keys. Repeat for multiple keys.
  --offline-keys          Install --ssh-key files before boot on fresh macOS (requires host sudo).
  --no-remote-login       Disable guest SSH.
  --network <network>     Network mode: shared (default), restricted, dual, host-only, private, or
                          none.
  --network-address <network-address>
                          Reserve this guest IPv4 address in an available /24.
  --network-policy <network-policy>
                          Read the host's JSON allowlist and service bindings for restricted mode.
  --network-group <network-group>
                          Local group of peers on one Mac. Requires --network private.
  --ephemeral             Delete the guest after shutdown.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook install cancel

```text
OVERVIEW: Request cancellation of an active install or import by VM name.

USAGE: spook install cancel <name>

ARGUMENTS:
  <name>                  VM name.

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook run

```text
OVERVIEW: Start a stopped machine.

USAGE: spook run <name> [--if-instance <if-instance>] [--volume <volume> ...] [--share <share>] [--password-stdin]

ARGUMENTS:
  <name>                  VM name.

OPTIONS:
  --if-instance <if-instance>
                          Require the target VM to have this instance UUID.
  --volume <volume>       Attach a named data disk for this boot. Repeatable.
  --share <share>         Share a host directory read-only for this boot.
  --password-stdin        Read passwords from a pipe.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook restart

```text
OVERVIEW: Shut down and boot again.

USAGE: spook restart <name> [--force]

ARGUMENTS:
  <name>                  VM name.

OPTIONS:
  --force                 Cut power. Unsaved work can be lost.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook ps

```text
OVERVIEW: List active VMs.

USAGE: spook ps [--all] [--watch] [--interval <interval>]

OPTIONS:
  -a, --all               Include stopped guests.
  --watch                 Refresh continuously. JSON writes one array per line.
  --interval <interval>   Refresh interval in seconds (0.25–3600). (default: 2.0)
  --version               Show the version.
  -h, --help              Show help information.
```

## spook top

```text
OVERVIEW: Monitor guests interactively. Arrow keys select, Return shows the IP, q quits.

USAGE: spook top [--interval <interval>]

OPTIONS:
  --interval <interval>   Refresh interval in seconds (0.25–3600). (default: 2.0)
  --version               Show the version.
  -h, --help              Show help information.
```

## spook stats

```text
OVERVIEW: Show host load, VM allocations and uptime.

USAGE: spook stats [--watch] [--interval <interval>]

OPTIONS:
  --watch                 Refresh continuously.
  --interval <interval>   Refresh interval in seconds (0.25–3600). (default: 2.0)
  --version               Show the version.
  -h, --help              Show help information.
```

## spook inspect

```text
OVERVIEW: Show guest configuration and state as JSON.

USAGE: spook inspect <name>

ARGUMENTS:
  <name>                  VM name.

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook ip

```text
OVERVIEW: Print the reserved IPv4 address, if one exists.

USAGE: spook ip <name>

ARGUMENTS:
  <name>                  VM name.

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook pause

```text
OVERVIEW: Pause execution.

USAGE: spook pause <name>

ARGUMENTS:
  <name>                  VM name.

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook suspend

```text
OVERVIEW: Save a persistent local macOS VM to disk and release its slot.

Warning: Disk suspend can stop the VM unexpectedly and lose unsaved work. Test only on disposable
guests. Use spook pause for a temporary pause in memory.

USAGE: spook suspend <name> [--discard]

ARGUMENTS:
  <name>                  VM name.

OPTIONS:
  --discard               Permanently discard a saved state, losing unsaved work.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook resume

```text
OVERVIEW: Resume a paused or suspended VM.

USAGE: spook resume <name>

ARGUMENTS:
  <name>                  VM name.

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook stop

```text
OVERVIEW: Request shutdown without cutting power.

USAGE: spook stop <name> [--if-instance <if-instance>] [--force]

ARGUMENTS:
  <name>                  VM name.

OPTIONS:
  --if-instance <if-instance>
                          Require the target VM to have this instance UUID.
  --force                 Cut power. Unsaved work can be lost.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook rm

```text
OVERVIEW: Delete a stopped VM and its snapshots.

USAGE: spook rm <name> [--if-instance <if-instance>] [--yes]

ARGUMENTS:
  <name>                  VM name.

OPTIONS:
  --if-instance <if-instance>
                          Require the target VM to have this instance UUID.
  --yes                   Confirm deletion or replacement.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook logs

```text
OVERVIEW: Read the daemon’s lifecycle log for a VM.

USAGE: spook logs <name> [--since <since>] [--follow]

ARGUMENTS:
  <name>                  VM name.

OPTIONS:
  --since <since>         Restrict history, for example 30m, 1h or 2d.
  -f, --follow            Follow new events.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook events

```text
OVERVIEW: Stream daemon lifecycle events.

USAGE: spook events [--since <since>] [--follow] [--once]

OPTIONS:
  --since <since>         Restrict history, for example 30m, 1h or 2d.
  -f, --follow            Follow new events.
  --once                  Print the recent history and exit.
  --version               Show the version.
  -h, --help              Show help information.
```
