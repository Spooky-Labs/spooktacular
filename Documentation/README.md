# Spooktacular documentation

Start with the [operator guide](SpookCore.docc/GettingStarted.md), [SSH on a headless Mac](SpookCore.docc/GuestAccess.md), [shutdown](SpookCore.docc/Lifecycle.md), or the [architecture walkthrough](SpookCore.docc/Architecture.md). The generated archive adds symbol navigation, the [CLI reference](../docs/commands.md), diagrams, and a guided tutorial with a knowledge check.

## Build and read locally

Use an Apple Silicon Mac with the project's Xcode 27 toolchain selected, SwiftPM, and the Ruby dependencies in the Gemfile. From the repository root, run the following commands.

```sh
bundle install
bundle exec fastlane mac docc
open build/Documentation/Spooktacular.doccarchive
```

The archive includes the navigator index for Xcode. For the browser version, serve the static output over HTTP and open [the local reference](http://127.0.0.1:8080/documentation/spookcore/) or [the interactive tutorial](http://127.0.0.1:8080/tutorials/spooktacular/).

```sh
/usr/bin/ruby -run -e httpd -- --bind-address=127.0.0.1 --port=8080 build/Documentation/site
```

The default site serves from the web root. For a routing rehearsal under a project path, build with `DOCC_BASE_PATH=/spooktacular/guide bundle exec fastlane mac docc` and mount the resulting site at that path. The lane replaces only its generated products under `build/Documentation`. It does not deploy or replace the existing website.

## Maintain the reference

1. Place a `///` summary directly above each authored declaration, including its attributes. Describe side effects, limits, failure modes, and any parameters whose meaning or units are unclear. Keep authentication material out of examples.
2. Link related symbols with double backticks. Update [the landing page](SpookCore.docc/SpookCore.md) and the task groups for [CLI](SpookCore.docc/CLI.md), [Spook](SpookCore.docc/Spook.md), and [Manager](SpookCore.docc/Manager.md) when responsibilities change.
3. For command grammar changes, update the man page and run `ruby fastlane/cli_reference.rb PATH_TO_SPOOK --write` with the rebuilt CLI. The DocC lane inserts the generated reference into a temporary catalog alongside the shared brand banner and terminal example.
4. Keep the light, dark, and high-density diagram variants together in [Resources](SpookCore.docc/Resources). Include alternative text and explain the workflow in prose. Run the lane and review both appearances.
5. Check the Xcode archive, the tutorial assessment, and `build/Documentation/coverage.json`. Run `swift test` for changes to Swift source.

### What coverage means

The shipped interfaces are the CLI and the service protocol. The repository has no public Swift library product. The SwiftPM target `SpookCore` combines CLI, daemon, and shared code for testing. Its symbol graph includes internal declarations and their public or package-level counterparts. Private helpers and the two executable entry files are outside that target. The CLI entry function still has a source comment for Quick Help.

The [builder](../fastlane/documentation.rb) excludes compiler-generated initializers without their own source locations, including automatic Codable and memberwise forms. It fails on missing declaration comments, DocC warnings, empty symbol summaries, or absent static pages. A generated page count also includes articles, tutorials, and framework extension groups. It differs from the authored symbol count.

## Recommended publishing plan

| Use | Decision |
| --- | --- |
| CLI users | Keep terminal help and the man page available offline. Publish the generated command guide, first boot, guest access, lifecycle, and storage articles together. |
| Contributors | Keep Quick Help and the linked Swift reference. Use the control-path diagram and XPC walkthrough to explain where to change behavior. |
| Learning | Start with the read-only [preflight tutorial](SpookCore.docc/FirstSession.tutorial). Its steps compare shell examples and include a quiz. They do not execute anything on a reader’s machine. |
| Team distribution | Share the indexed archive for Xcode. The existing verification workflow runs the same Fastlane lane on pull requests, main builds, and version tags. |
| Website | [spooktacular.io/docs](https://spooktacular.io/docs/) renders the catalog, tutorial and Swift symbols as HTML from DocC render nodes. [Preview the website](../website/README.md) to check links, search, themes and motion. |
| Later | Consider short captioned recordings if a visual task warrants them. Revisit language switching if Spooktacular ships a second source-language API. The Swift XPC protocol uses Objective-C interoperability internally. |

The checkout may contain unreleased commands. Build versioned documentation from the matching tag before advertising it as the reference for a released binary.

See [Apple’s guide to documenting apps and packages](https://developer.apple.com/documentation/xcode/documenting-apps-frameworks-and-packages), [Swift DocC](https://www.swift.org/documentation/docc/), and [distributing documentation](https://developer.apple.com/documentation/xcode/distributing-documentation-to-other-developers) for authoring and hosting background.
