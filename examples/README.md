# First-boot runner examples

Choose one script for a fresh Apple Silicon macOS guest with outbound HTTPS. Review the URL, SHA-256 digest and installation steps in your checkout before running it. Both examples require Spooktacular 0.7.0 or later.

| Script | Guest installation | Next step |
| --- | --- | --- |
| [GitHub Actions](github-runner.sh) | Runner 2.339.1 in `~/actions-runner` | [Register with GitHub](https://docs.github.com/en/actions/how-tos/manage-runners/self-hosted-runners/add-runners) |
| [GitLab](gitlab-runner.sh) | GitLab Runner 19.7.0 in `~/bin` | [Configure the user session and register](https://docs.gitlab.com/runner/install/osx/) |

From the repository root, run the following as the host operator. Substitute `gitlab-runner.sh` for GitLab. Use a different VM name for each installation.

```sh
spook create build --user builder --user-data ./examples/github-runner.sh
spook run build
```

Authorize the host writer at creation and set the guest password on first boot. Use [your own client](../Documentation/Guides/GuestAccess.md) to connect. For an offline SSH public key, add `--offline-keys --ssh-key ~/.ssh/id_ed25519.pub` to the create command. Only add `--no-remote-login` if you have another way to inspect the result and register the runner.

User data starts as guest root. Each example switches to `SPOOK_GUEST_USER` before downloading or installing software. It verifies the archive or binary and runs a version check. Inside the guest, read `/private/var/db/com.spooktacular.user-data/exit-code` as root. Zero means installation succeeded. A missing result can indicate pending or interrupted work. The script runs once. Retry on a fresh guest.

Register separately with short-lived credentials. Keep tokens, keys and runner state out of the script and template. Install Xcode or other job dependencies separately. Limit self-hosted jobs to trusted workloads. Verify the runner is online with your provider before scheduling work.

To update a runner, review the upstream release and change its URL and trusted checksum together. For older JSON recipes see the [migration guide](../Documentation/Guides/Migration.md).

## Build an unbooted image with Packer

Use [image.pkr.hcl](image.pkr.hcl) on an Apple silicon Mac with a configured Spooktacular service, Packer, ORAS and write access to a private repository. Start in an empty build directory. Choose a new tag and confirm that you have permission to distribute the image.

```sh
packer validate -var reference=registry.example.org/team/macos:v1 /path/to/examples/image.pkr.hcl
packer build -var reference=registry.example.org/team/macos:v1 /path/to/examples/image.pkr.hcl
```

Packer runs the CLI locally with no guest connection. Keep the resulting `seed-*.json` as the CI artifact. Distribute its immutable `reference` through reviewed Mac profiles. A failed step leaves its uniquely named resources available for inspection. Check the tag before retrying a timed-out push. Only a successful build removes the temporary local template and seed.
