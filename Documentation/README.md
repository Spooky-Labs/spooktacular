# 👻 Spooktacular handbook

Choose a task below or [search the handbook](https://spooktacular.io/docs/). These pages describe the checkout you’re reading. Compare `spook --version` and `spook service status` with the [release you installed](https://github.com/Spooky-Labs/spooktacular/releases/latest) before copying commands.

![The operator starts a VM through the host service.](Assets/run.svg)

| I want to… | Start here |
| --- | --- |
| 🖥️ Run macOS on Apple Silicon | [Install](Guides/Installation.md) → [Create and boot](Guides/GettingStarted.md) → [Preflight tutorial](Guides/Tutorial.md) |
| 🐧 Run Linux | [Import an installed ARM64 EFI disk](Guides/Linux.md) |
| 🔑 Prepare a new guest | [First-boot scripts and public keys](Guides/GuestAccess.md) · [Migrate existing automation](Guides/Migration.md) |
| 🧰 Install runner software | [First-boot setup](Guides/RunnerSetup.md) · [Bash examples](../examples/README.md) |
| 💾 Protect a VM | [Shutdown and restart](Guides/Lifecycle.md) · [Snapshots and templates](Guides/Storage.md) · [Dedicated disks](Guides/IndependentStorage.md) |
| 📦 Share a template across Macs | [Publish and pin an OCI image](Guides/Registry.md) |
| ☁️ Operate EC2 Mac | [Deploy](Guides/AWS.md) · [Test recovery](Testing/EC2Storage.md) · [Benchmark](Testing/Benchmarking.md) · [Check a release](Testing/EC2Retest.md) |
| 🖥️ Connect multiple Macs (private preview) | [Set up Server](Guides/Server.md) → [Connect Desktop](Guides/Desktop.md) |
| 📋 Schedule a group of VMs (private preview) | [Prepare profiles and preview YAML or TOML](Guides/LaunchTemplates.md) |
| 🧪 Check the previews | [Server integration checks](Testing/ServerTesting.md) |
| 📖 Look up a command | [Defaults and previews](Reference/Commands.md) · [Generated help](Reference/GeneratedCommands.md) · [Manual](../Installer/Resources/spook.1) |
| 🔍 Trace a request | [Architecture](Architecture/Overview.md) · [Swift implementation](Architecture/SpookCore.md) · [Concurrency](Architecture/SwiftConcurrency.md) |

## Edit a guide

Write ordinary Markdown here. Use one title, a short opening paragraph, then level-two headings for searchable sections. Link to other files with relative paths. Put shell examples in fenced code blocks and say where each one runs. Include a way to verify the result before cleanup.

The [site renderer](../website/scripts/handbook.mjs) reads chapters from `Guides/`, `Reference/`, `Architecture/` and `Testing/`. Keep public URLs and section anchors stable. Add new chapters to [navigation](../website/src/lib/Docs.svelte) and this index. Put shared illustrations in `Assets/`. The [Homebrew maintainer guide](Reference/Homebrew.md) and [OpenSSF evidence](Compliance/OpenSSF.md) are available as standalone Markdown.

Edit [the command introduction](Reference/Commands.md) by hand. Regenerate [CLI help](Reference/GeneratedCommands.md) and [third-party notices](../Installer/Resources/ThirdPartyNotices.txt) with `ruby fastlane/cli_reference.rb PATH_TO_SPOOK --write`. Update the [manual](../Installer/Resources/spook.1) when CLI behavior changes.

The [download map](../website/scripts/downloads.json) preserves direct links when source files move. The domain and generated agent index live in `website/static/`. Run `ruby .github/scripts/agent-index.rb` after updating release references.

Run `bundle exec ruby .github/scripts/check-docs.rb` from the repository root for offline link and SVG checks. Follow the [website guide](../website/README.md) to preview or test the complete site with Node.js. Markdown edits alone require no Swift build.
