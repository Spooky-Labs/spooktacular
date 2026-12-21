# 👻 Spooktacular handbook

Choose a task below or [search the handbook](https://spooktacular.io/docs/). These pages describe the checkout you’re reading. Compare `spook --version` and `spook service status` with the [release you installed](https://github.com/Spooky-Labs/spooktacular/releases/latest) before copying commands.

![The operator starts a VM through the host service.](../docs/assets/run.svg)

| I want to… | Start here |
| --- | --- |
| 🖥️ Run macOS on Apple Silicon | [Install](Installation.md) → [Create and boot](GettingStarted.md) → [Preflight tutorial](Tutorial.md) |
| 🐧 Run Linux | [Import an installed ARM64 EFI disk](Linux.md) |
| 🔑 Prepare a new guest | [First-boot scripts and public keys](GuestAccess.md) · [Migrate existing automation](../docs/migration.md) |
| 🧰 Install runner software | [Environments](Environments.md) · [Recipe sources](../Environments/README.md) |
| 💾 Protect a VM | [Shutdown and restart](Lifecycle.md) · [Snapshots and templates](Storage.md) · [Dedicated disks](IndependentStorage.md) |
| ☁️ Operate EC2 Mac | [Deploy](AWS.md) · [Test recovery](../docs/ec2-storage.md) · [Benchmark](Benchmarking.md) · [Check a release](../docs/ec2-retest.md) |
| 🧪 Test the separate server preview | [Server integration checks](ServerTesting.md) |
| 📖 Look up a command | [Defaults and previews](Commands.md) · [Generated help](../docs/commands.md) · [Manual](../docs/spook.1) |
| 🔍 Trace a request | [Architecture](Architecture.md) · [Swift implementation](SpookCore.md) · [Concurrency](../docs/swift-concurrency.md) |

## Edit a guide

Write ordinary Markdown here. Use one title, a short opening paragraph, then level-two headings for searchable sections. Link to other files with relative paths. Put shell examples in fenced code blocks and say where each one runs. Include a way to verify the result before cleanup.

The [site renderer](../website/scripts/handbook.mjs) uses the filename for the public route. Keep existing filenames and section anchors stable. Add new chapters to [navigation](../website/src/lib/Docs.svelte) and this index. Existing operations checklists in `docs/` are shared with the handbook. Their routes are listed in the renderer. Keep the command reference generated from the executable with `ruby fastlane/cli_reference.rb PATH_TO_SPOOK --write`. Update the manual when CLI behavior changes.

Run `bundle exec ruby .github/scripts/check-docs.rb` from the repository root for offline link and SVG checks. Follow the [website guide](../website/README.md) to preview or test the complete site with Node.js. Markdown edits alone require no Swift build.
