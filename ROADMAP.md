# Spooktacular roadmap

The first target is a headless Apple silicon Mac running macOS 27 with two independent macOS builders. Keep the CLI usable over SSH, with a single per-host service and local XPC. Checkboxes track source changes. A checked item still needs release and host validation.

## Priorities through December 2027

Focus on safe single-host operation, reliable guest provisioning, bounded concurrency and verifiable releases. Track security work in the [Silver review](docs/silver.md). Keep the daemon local and unprivileged. A hosted fleet control plane, remote daemon listener and automatic execution of community recipes are outside this plan. Revisit priorities with maintainers before changing those trust boundaries.

## Next release priorities

```mermaid
flowchart TD
    accTitle: Overview
    accDescr: The target is two independent macOS builders on one Mac. Installation fixes can ship while we test storage recovery on EC2 Mac.
    release(["First boot"]):::start
    subgraph installs["01  /  INSTALLS"]
        access("Check destination") --> cancel("Cancel one job") --> retry(["Retry safely"]):::goal
    end
    subgraph ebs["02  /  EBS STORAGE"]
        mounts[("APFS on EBS")] --> restore("Restore VM A") --> live(["VM B stays live"]):::goal
    end
    subgraph ci["03  /  CI READINESS"]
        login("Verify setup") --> isolation("Test boundaries") --> builds(["Compare runs"]):::goal
    end
    release --> installs
    release --> ebs
    release --> ci
```

**Goal.** An operator can start a build, diagnose a failed install and retry safely over SSH. A second guest should keep working throughout. The diagrams show what to validate next. Checked items below identify the commands already implemented.

### 1. Make installation failures recoverable on every Mac

```mermaid
flowchart TD
    accTitle: Installs
    accDescr: Check both disks before downloading. If an install fails, reclaim just its staging files so the other VM keeps running.
    create(["spook create"]):::start --> access("Check access")
    create --> room("Check capacity")
    access & room --> check{"Ready?"}
    check -->|No| explain("Explain failure"):::hold
    check -->|Yes| install("Install guest")
    install -->|Done| boot(["Boot VM A"]):::goal
    install -->|Cancel| stop("Clear staging")
    stop --> retry(["Safe to retry"]):::goal
    explain -.-> retry
```

- [ ] **Check the real destination before a download.** Reuse `spook doctor --storage PATH` validation consistently in create and move. Run checks in the signed service. Report the mount, ownership, available bytes and the failing operation. Distinguish access denied, wrong disk, offline storage and insufficient space. Never infer a TCC grant from an error code. Keep dry runs read-only. Require explicit consent for a temporary create, write and remove probe.
- [ ] **Budget for both filesystems.** Account for the cached download, local IPSW staging, install writes and a host reserve. Avoid counting the same APFS container’s capacity twice. Explain estimates in text and JSON. Recheck during long operations and handle out-of-space errors without committing an incomplete guest.
- [ ] **Cancel one install safely.** Exercise `spook install cancel NAME` against a job that finishes while cancellation is in flight. Connect Ctrl+C and a separate `spook cancel NAME` to the same path. Support download cancellation and [Apple’s installer progress cancellation](https://developer.apple.com/documentation/virtualization/vzmacosinstaller/progress). Distinguish an explicit request from a lost SSH session. Wait for termination before releasing the installer slot. Delete only the failed job’s staging files.
- [ ] **Release test.** Exercise a full cache disk, a full guest volume, a denied directory, a disconnect, two cancel requests and a cancel racing with completion. Use disposable capacity-limited test volumes. Require an actionable error, stable JSON, no secrets in logs, no loss of existing data, a successful retry without restarting the daemon and uninterrupted commands on the other guest.

### 2. Validate independent EBS storage in parallel

```mermaid
flowchart TD
    accTitle: EBS
    accDescr: Test two mounted disks on the same Mac with SIP enabled. Restore A from a snapshot while B answers every probe.
    service(["spookd"]):::start --> probe{"Access?"}
    probe -->|No| fallback("Keep root EBS"):::hold
    probe -->|Yes| a[("Volume A")]
    probe -->|Yes| b[("Volume B")]
    a --> restore("Restore A") --> verify("Verify UUID")
    b --> ping("Probe VM B")
    verify --> pass(["A restored, B live"]):::goal
    ping --> pass
```

- [ ] Start with the [AWS deployment guide](Documentation/SpookCore.docc/AWS.md) and the [no-grant experiment](docs/ec2-storage.md#test-without-changing-privacy-settings). Compare the default library, one extra library disk and a disk per VM using the same signed build. Record mount identities, OS build, responsible code and outcomes. Keep SIP enabled and privacy policy unchanged.
- [ ] If a separate mount fails, document the exact blocked operation. Only evaluate managed or interactive grants in a separate, explicitly approved test. Keep the root EBS path available. Do not delay installation fixes while waiting for a fleet policy decision.
- [ ] Before recommending separate EBS disks, pass cold restart, missing and wrong-volume refusal, move, detach, reattach and snapshot recovery. Restore A while B answers every probe. Recheck on an M4 or M4 Pro before making claims about those hosts.

### 3. Make CI readiness predictable, then scale

```mermaid
flowchart TD
    accTitle: CI
    accDescr: Prepare a guest on disk. Check the script result or verify a trusted SSH login, then check workload connectivity and isolation before comparing builds.
    disk(["Prepare disk"]):::start --> boot("Boot guest")
    boot -->|Script| setup("Check exit code")
    boot -->|Public key| auth("Verify SSH login")
    setup & auth --> web("Test required endpoints")
    web --> secure{"Isolated?"}
    secure -->|No| stop("Hold jobs"):::hold
    secure -->|Yes| test("Run same build")
    test --> bare("Bare Mac")
    test --> one("One VM")
    test --> two("Two VMs")
    bare & one & two --> report(["Compare runs"]):::goal
```

- [ ] Distinguish booted, SSH greeting, authenticated command, setup completion and workload HTTPS in machine-readable output. Keep the existing `--wait` behavior. A CI run must be able to identify a bad key, a failed script or a blocked endpoint without parsing human text.
- [ ] Verify access boundaries between the host, guests and EC2 metadata before running untrusted jobs. Test one clean runner and one independent long-lived guest across a host reboot.
- [ ] Compare the same real build on the bare host, one guest and two simultaneous guests. Record cold and warm runs, time to readiness, wall time, failures and EBS configuration. Pilot on two hosts before expanding to ten. Defer a fleet server and automatic startup until storage and reboot behavior are repeatable.

## CLI and automation · in source

- [x] Add a keyboard dashboard, watch mode, uptime, optional guest metrics, service events and per-machine history.
- [x] Support interactive creation, reusable profiles, configuration overrides, previews and noninteractive output.
- [x] Add timed remote commands, batch execution, file transfers, cached-image cleanup and APFS accounting.
- [x] Generate the command reference and completions from the parser and check the manual against the built binary.

## Concurrent guest operations

Follow the [Swift concurrency plan](docs/swift-concurrency.md) for Apple guidance, the migration sequence and acceptance checks.

- [x] Move the CLI, daemon and SwiftPM tests to Swift 6 with a checked XPC handoff.
- [x] Suspend asynchronous commands during XPC requests and collect guest statistics with a bounded task group.
- [ ] Migrate SSH greeting and lifecycle polling to suspending waits.
- [x] Verify an unattended SSH login with `spook wait NAME --authenticated`.
- [ ] Add opt-in parallel batch execution while keeping existing scripts sequential.
- [x] Report host MTU as context and check guest HTTPS against each recipe’s download endpoint.

## Unattended macOS provisioning

- [x] Run a trusted Bash script once in a fresh guest with `--user-data` and Remote Login disabled.
- [x] Authorize public keys directly on the stopped disk with `--offline-keys`. Keep the private key on the host.

- [x] Set username, full name, Remote Login and automatic login on first boot. Accept the initial password through standard input without saving it in machine records.
- [x] Accept multiple SSH public keys and support a retry after a slow first boot.
- [x] Provide a standalone `spook wait NAME` and configurable `--timeout` in seconds.
- [x] Support additional standard accounts after the initial administrator. Keep each password out of command arguments, logs, profiles and templates.
- [ ] Distinguish SSH port readiness, authenticated guest readiness and completion of optional setup steps. Report each state as JSON.

Apple evaluates [guest provisioning](https://developer.apple.com/documentation/virtualization/vzmacguestprovisioningoptions) only at first boot after restoration. An existing guest needs an authenticated in-guest operation for account changes.

## Templates and storage

- [x] Place each persistent guest and its snapshots on a dedicated APFS mount. Support offline moves, detachment and registration.
- [ ] Verify [independent EBS recovery on EC2 Mac](docs/ec2-storage.md) while a second guest stays available.

- [x] Capture stopped machines with `spook template create TEMPLATE --from NAME`. Preserve the disk, auxiliary storage or EFI variables, and hardware model. Assign a fresh Mac hardware identifier, MAC address, SSH alias and subnet to each child.
- [x] Create disposable children with `--from TEMPLATE --ephemeral`. Keep templates independent of the source and allow removing them while children exist.
- [x] Implement named offline snapshots, listing, atomic restore and removal. A rollback covers VM files and configuration. It excludes RAM and host shares.
- [ ] Boot two children from the same fresh template and verify separate writes. Repeat with a prepared Xcode image. Document sanitization of guest SSH host keys, authorized keys, signing keychains, Apple IDs and CI secrets before reuse.
- [ ] Evaluate compacting deep [DiskImageKit](https://developer.apple.com/documentation/diskimagekit) stacks. Benchmark an optional local cache against direct EBS reads before enabling one.

## Shared folders and guest startup

- [ ] Add explicit read-only [VirtioFS shares](https://developer.apple.com/documentation/virtualization/vzvirtiofilesystemdeviceconfiguration) and opt-in writable artifact directories. Restrict host access to paths approved by the operator and service account. Check automount under /Volumes.
- [x] Add `--setup FILE` for one-time setup over authenticated SSH. Capture exit status and logs, support explicit retry, and keep the VM available for diagnosis on failure.
- [ ] Add a separate recurring boot job. Install a reviewed copy of the script and a [LaunchDaemon](https://developer.apple.com/library/archive/documentation/MacOSX/Conceptual/BPSystemStartup/Chapters/CreatingLaunchdJobs.html) inside the guest. Use an unprivileged account by default. Wait for required mounts and network access. A LaunchAgent requires a login session. Mounting a share alone never executes a script.

## Remote access and networking

- [ ] Generate `spook ssh-config NAME` with ProxyJump through the EC2 Mac. Test host key pinning, SCP and host replacement.
- [ ] Prototype opt-in `--publish 2221:22/tcp` and `spook network ports NAME` with [vmnet forwarding](https://developer.apple.com/documentation/vmnet/vmnet_network_configuration_add_port_forwarding_rule%28_%3A_%3A_%3A_%3A_%3A_%3A%29). Support TCP and UDP, reject duplicate ports and persist rules for network recreation. The API accepts an internal IPv4 or IPv6 address and two ports. It has no external bind address. Test loopback, LAN, VPC, VPN, security groups and host firewall behavior before promising private exposure.
- [ ] Keep per-guest NAT by default. Explore named shared networks and host-only networks. Verify access to the host, peers and external destinations on each topology.
- [ ] Check [EC2 metadata settings](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/configuring-instance-metadata-options.html) with no credential retrieval. Verify guest access is blocked before using untrusted runners. Separate subnets alone provide no such guarantee.

## Declarative configuration

- [ ] Add `spook create --file spook.yaml` and a dry-run validator. Include template or image, CPU, memory, disk, initial account, public key paths, network rules, shares, setup and lifecycle. Reject unknown fields, conflicting flags and plaintext passwords. Keep stdin compatible with secret managers.
- [ ] Document a reproducible two-builder example with distinct subnets and writable outputs.

## EC2 M4 and M4 Pro operations

- [x] Check local virtualization, signing, service access and storage with `spook doctor`.
- [ ] Extend diagnostics to check host subnet conflicts and EC2 metadata exposure.
- [x] Show host capacity, load and per-VM allocations with `spook stats`. Use `--guest` for measured counters via trusted SSH.
- [ ] Validate resource headroom with two busy builders on M4 and M4 Pro hosts.
- [x] Select a dedicated APFS folder using `spook config set storage.path /Volumes/VMs/Library` and check the volume identity.
- [ ] Verify mount and encryption behavior on EBS before recommending an EC2 storage layout.
- [ ] `--autostart` restores selected machines on host restart after storage is mounted. Skip disposable and unprovisioned guests. Respect the two-Mac limit and use bounded retries.
- [ ] `spook system df` distinguishes logical size, allocated blocks and shared APFS extents. `spook system prune` previews candidates and requires confirmation. Protect active machines, templates and snapshots.
- [ ] Run the readiness, storage, reboot, network, remote SSH and guest bootstrap checks on an approved [EC2 Mac](https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/ec2-mac-instances.html). Record AMI, instance type, EBS settings and timings. No EC2 allocation is part of local testing.

## Distribution

- [x] Use Fastlane for builds, Developer ID Match synchronization, notarization, artifact verification and draft staging. Keep signing credentials out of pull-request builds.
- [ ] Populate the private encrypted Match store, rehearse with GitHub Actions, and verify a clean installation before the next release.
