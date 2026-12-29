# Install a runner at first boot

Use one Bash script to install GitHub Actions Runner or GitLab Runner in a fresh macOS guest. Spooktacular stages the script while the guest disk is offline. The guest downloads the runner after boot. You register it with your CI provider separately.

## Choose a script

Use the [GitHub script](../../examples/github-runner.sh) or [GitLab script](../../examples/gitlab-runner.sh) from the same source tag as your CLI. Review the entire script, including the download URL and SHA-256 digest. These examples require Spooktacular 0.7 or later and a fresh Apple Silicon macOS guest with outbound HTTPS.

## Prepare the guest

Run these commands from the repository root as the host operator. For GitLab, substitute `./examples/gitlab-runner.sh`. If you have an unbooted template, add `--from clean` to the create command, replacing `clean` with your template name.

```sh
spook create build --user builder --user-data ./examples/github-runner.sh
spook run build
```

Authorize the signed writer on the host when prompted. Set a guest password on first boot. Remote Login is enabled by default. See [guest access](GuestAccess.md) to install a public key at creation or run with Remote Login disabled.

The guest runs user data once as root. Spooktacular sets `SPOOK_GUEST_USER` to the initial guest login. Both samples reject root as the target and switch to that user **before** downloading, verifying or installing the runner. Put your own user-level steps inside the quoted `INSTALL` block. Keep passwords, tokens and registration state out of the VM template.

## Verify before registering

VM startup and runner installation finish at different times. Inside the guest, check the result as an administrator.

```sh
sudo cat /private/var/db/com.spooktacular.user-data/exit-code
```

A zero means the runner passed its version check. A missing result means setup may still be running or was interrupted. If setup failed, check DNS, outbound HTTPS and the pinned checksum. Correct the script or network and create a fresh VM. Restarting a claimed job does not retry it.

As the initial guest user, run `~/actions-runner/bin/Runner.Listener --version` for GitHub or `~/bin/gitlab-runner --version` for GitLab. Follow the [provider registration instructions](../../examples/README.md) and confirm the runner is online before assigning jobs. Install Xcode separately if your workload requires it.

## Choose who registers the runner

The local scripts install software. Your automation supplies registration and cleanup. The separate [Server pilot](../Testing/ServerTesting.md#plan-a-live-pilot) can request a just-in-time configuration for a trusted GitHub Actions scale set. Keep registration secrets out of the template and use a dedicated runner profile. A general Desktop launch does not register a runner.

## Migrate an existing job

If you used `spook environment run`, split creation and startup as shown above. Put your install steps and checks in the script. See [the migration guide](Migration.md) for moving off JSON and signed registry references.

## Keep data across VM resets

Attach an [independent data disk](Storage.md#keep-data-separate) when a workspace must survive VM removal or snapshot restore. Keep credentials out of shared caches.
