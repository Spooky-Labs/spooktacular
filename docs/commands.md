# Spook command reference

Generated from the development CLI. See [the manual](spook.1) for examples and safety notes.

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

## spook environment build

```text
OVERVIEW: Resolve local inheritance into a portable environment.

USAGE: spook environment build <file> --output <output>

ARGUMENTS:
  <file>                  Recipe or self-contained environment file.

OPTIONS:
  --output <output>       Destination file.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook environment inspect

```text
OVERVIEW: Show the resolved guest setup steps without running them.

USAGE: spook environment inspect <file>

ARGUMENTS:
  <file>                  Recipe or self-contained environment file.

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook environment apply

```text
OVERVIEW: Install an environment on an existing running guest over SSH.

USAGE: spook environment apply <name> <file>

ARGUMENTS:
  <name>                  Running VM name.
  <file>                  Recipe or self-contained environment file.

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook environment push

```text
OVERVIEW: Publish an environment with ORAS and sign it with Cosign.

USAGE: spook environment push <file> <reference>

ARGUMENTS:
  <file>                  Recipe or self-contained environment file.
  <reference>             OCI registry reference.

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook environment pull

```text
OVERVIEW: Verify and download a signed environment.

USAGE: spook environment pull <reference> --output <output> [--identity <identity>]

ARGUMENTS:
  <reference>             OCI registry reference.

OPTIONS:
  --output <output>       Destination file.
  --identity <identity>   Expected GitHub Actions signing workflow URL for other publishers.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook environment run

```text
OVERVIEW: Create a VM and install a local recipe or signed registry environment.

USAGE: spook environment run [<options>] <environment> --name <name>

ARGUMENTS:
  <environment>           Local file or oci://registry/repository:tag.

OPTIONS:
  --name <name>           New VM name.
  --host-key <host-key>   Linux guest SSH host public key file.
  --ssh-key <ssh-key>     First-boot SSH public key for macOS.
  --password-stdin        Supply macOS password on stdin.
  --image <image>         Installed ARM64 EFI Linux disk.
  --ipsw <ipsw>           Local macOS restore image.
  --user <user>           Guest user.
  --cpus <cpus>           Number of CPUs.
  --memory <memory>       Guest memory.
  --disk <disk>           macOS boot disk capacity.
  --ephemeral             Delete the VM on stop.
  --volume <volume>       Attach a named data disk for this boot.
  --share <share>         Read-only installation directory.
  --identity <identity>   Expected GitHub Actions signing workflow URL for other publishers.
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

USAGE: spook doctor [--storage <storage>] [--guest <guest>]

OPTIONS:
  --storage <storage>     Check service read access to an existing Spooktacular folder on this APFS
                          mount.
  --guest <guest>         Check the guest SSH greeting and batch OpenSSH login independently.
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

## spook image pull

```text
OVERVIEW: Download and verify the latest compatible macOS image.

USAGE: spook image pull

OPTIONS:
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
OVERVIEW: Show guest subnets and MAC addresses.

USAGE: spook network list

OPTIONS:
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

## spook account add

```text
OVERVIEW: Create a standard account with two passwords on stdin.

USAGE: spook account add <name> --user <user> [--password-stdin]

ARGUMENTS:
  <name>                  VM name.

OPTIONS:
  --user <user>
  --password-stdin        Read passwords from a pipe.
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
OVERVIEW: Set defaults.cpus, defaults.memory, defaults.disk, defaults.timeout, profiles.NAME.KEY or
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
  --offline-keys          Install --ssh-key files before boot on fresh macOS (requires host sudo).
  --user-data <user-data> Stage a first-boot Bash script as guest root (fresh macOS only).
  --ipsw <ipsw>           Local macOS restore image.
  --image <image>         Installed ARM64 EFI raw disk.
  --from <from>           Source template.
  --cpus <cpus>           Virtual CPU count.
  --memory <memory>       Memory in GiB, e.g. 8G.
  --disk <disk>           Virtual disk size, e.g. 64G.
  --user <user>           Guest login name.
  --full-name <full-name> First administrator's display name.
  --ssh-key <ssh-key>     Public key file. Repeat for multiple keys.
  --auto-login            Enable graphical automatic login.
  --no-remote-login       Disable guest SSH.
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

USAGE: spook run <name> [--wait] [--wait-authenticated] [--volume <volume> ...] [--share <share>] [--setup <setup>] [--timeout <timeout>] [--ssh-key <ssh-key> ...] [--password-stdin]

ARGUMENTS:
  <name>                  VM name.

OPTIONS:
  --wait                  Wait for an SSH greeting. Login requires separate credentials.
  --wait-authenticated    Wait for a verified batch SSH login to a provisioned guest.
  --volume <volume>       Attach a named data disk for this boot. Repeatable.
  --share <share>         Share a host directory read-only for this boot.
  --setup <setup>         Run a local script in the guest.
  --timeout <timeout>     Timeout in seconds, 1–86400.
  --ssh-key <ssh-key>     Install a public key on first macOS boot. Repeatable.
  --password-stdin        Read passwords from a pipe.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook restart

```text
OVERVIEW: Shut down and boot again.

USAGE: spook restart <name> [--wait] [--wait-authenticated] [--setup <setup>] [--timeout <timeout>] [--ssh] [--password-stdin] [--force]

ARGUMENTS:
  <name>                  VM name.

OPTIONS:
  --wait                  Wait for SSH.
  --wait-authenticated    Wait for a verified batch SSH login to a provisioned guest.
  --setup <setup>         Run a local script in the guest.
  --timeout <timeout>     Timeout in seconds, 1–86400.
  --ssh                   Request shutdown using SSH and guest sudo.
  --password-stdin        With --ssh, read the guest sudo password from standard input.
  --force                 Cut power. Unsaved work can be lost.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook wait

```text
OVERVIEW: Wait for an SSH greeting, verified SSH login or guest HTTPS.

USAGE: spook wait [--authenticated] [--https <https>] <name> [--timeout <timeout>]

ARGUMENTS:
  <name>                  VM name.

OPTIONS:
  --authenticated         Run true over a fresh, verified batch SSH connection.
  --https <https>         Use verified batch SSH to check HTTPS from the guest to a DNS hostname.
  --timeout <timeout>     Timeout in seconds, 1–86400.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook provision

```text
OVERVIEW: Install SSH public keys on a running Mac or retry first-boot key setup.

Use only on a trusted network. Provisioning accepts the first host key for this VM and rejects
changed keys.

USAGE: spook provision <name> [--ssh-key <ssh-key> ...] [--timeout <timeout>] [--rotate-host-keys] [--password-stdin]

ARGUMENTS:
  <name>                  VM name.

OPTIONS:
  --ssh-key <ssh-key>     Install this public key instead of retrying the saved keys. Repeat for
                          multiple files.
  --timeout <timeout>     Timeout in seconds, 1–86400.
  --rotate-host-keys      Rotate a prepared Mac clone's SSH host keys using the trusted source
                          alias.
  --password-stdin        Read the existing guest password from a pipe.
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
OVERVIEW: Monitor guests interactively. Arrow keys select, Return opens SSH, q quits.

USAGE: spook top [--guest] [--interval <interval>]

OPTIONS:
  --guest                 Show CPU and memory use for the selected guest through trusted SSH.
  --interval <interval>   Refresh interval in seconds (0.25–3600). (default: 2.0)
  --version               Show the version.
  -h, --help              Show help information.
```

## spook stats

```text
OVERVIEW: Show host load, VM allocations and uptime.

USAGE: spook stats [--guest] [--watch] [--interval <interval>]

OPTIONS:
  --guest                 Measure CPU, memory, network and disk over trusted SSH for up to two
                          guests at a time.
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
OVERVIEW: Print the guest address.

USAGE: spook ip <name>

ARGUMENTS:
  <name>                  VM name.

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook ssh

```text
OVERVIEW: Open an interactive SSH session.

USAGE: spook ssh <name>

ARGUMENTS:
  <name>                  VM name.

OPTIONS:
  --version               Show the version.
  -h, --help              Show help information.
```

## spook exec

```text
OVERVIEW: Run a command after -- on one or all running guests.

USAGE: spook exec [<name>] [--all] [--timeout <timeout>] [--shell <shell>] -- [<command> ...]

ARGUMENTS:
  <name>
  <command>               Guest command and arguments after --.

OPTIONS:
  --all                   Run sequentially on all running guests with key authentication.
  --timeout <timeout>     Stop the local SSH process after this many seconds.
  --shell <shell>         Run one script with /bin/sh -c instead of literal arguments after --.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook cp

```text
OVERVIEW: Copy a file or directory between this Mac and VM:path.

USAGE: spook cp <source> <destination> [--timeout <timeout>]

ARGUMENTS:
  <source>
  <destination>

OPTIONS:
  --timeout <timeout>     Timeout in seconds, 1–86400.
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

## spook resume

```text
OVERVIEW: Resume a paused VM.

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

USAGE: spook stop <name> [--ssh] [--password-stdin] [--force]

ARGUMENTS:
  <name>                  VM name.

OPTIONS:
  --ssh                   Request shutdown using SSH and guest sudo.
  --password-stdin        With --ssh, read the guest sudo password from standard input.
  --force                 Cut power. Unsaved work can be lost.
  --version               Show the version.
  -h, --help              Show help information.
```

## spook rm

```text
OVERVIEW: Delete a stopped VM and its snapshots.

USAGE: spook rm <name> [--yes]

ARGUMENTS:
  <name>                  VM name.

OPTIONS:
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
