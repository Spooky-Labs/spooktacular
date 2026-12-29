# 🤝 Contributing to Spooktacular

![](.github/art/contribute.svg)

Pick one behavior you can demonstrate. A useful first change might turn a vague installer error into a clear next step, fix a command that fails when copied or add a test that proves a failed operation preserves a guest.

| What you’re changing | Where to start | How to check it |
| --- | --- | --- |
| 📖 A guide or example | [Documentation](Documentation/README.md) · [Runner scripts](examples/README.md) | [Run the portable checks](#check-documentation-and-examples-on-linux-or-macos) |
| ⌨️ CLI behavior | [Command tree](Sources/CLI/Arguments.swift) · [Arguments](https://github.com/Spooky-Labs/spooktacular/tree/main/Sources/CLI/Arguments) · [CLI tests](https://github.com/Spooky-Labs/spooktacular/tree/main/Tests/CLI) | Check the help output and add a case with a simulated transport. |
| 🖥️ VM lifecycle | [Manager](Sources/Daemon/Manager.swift) · [Boot and shutdown](Sources/Daemon/Manager+Lifecycle.swift) · [XPC and concurrency](Documentation/Architecture/SwiftConcurrency.md) | Exercise the success path and a refusal. Verify the VM state afterward. |
| 🎨 Website or GitHub artwork | [Website guide](website/README.md) | Check both themes, reduced motion and the static frame. |

The [migration guide](Documentation/Guides/Migration.md) explains which guest operations now belong to the operator’s tools. Keep release examples usable with the signed build and identify branch-only behavior.

Use [issues](https://github.com/Spooky-Labs/spooktacular/issues) for reproducible bugs and proposals. For a vulnerability, follow the [security policy](SECURITY.md).

## Build locally

Use an Apple silicon Mac with macOS 27 or later, Xcode 27, Ruby 3.3 and Bundler. Fork the repository and create a branch for your change. From the checkout, run the following commands.

```sh
xcodebuild -version
bundle install
bundle exec fastlane mac build
```

The build checks both products without distribution credentials. Running a VM also requires a properly signed daemon with virtualization and vmnet entitlements. You can use the [published package](https://github.com/Spooky-Labs/spooktacular/releases/latest) for a first installation on a clean host.

## Submit a change

Keep the pull request focused on a single behavior. Describe the command you tried, the expected result and the check you ran. Add automated tests for new functionality and regression tests for bug fixes. Exercise success and failure paths. For Swift changes, run `swift test` from the repository root. Identify any live VM checks separately.

When a command changes, update CLI help, `Installer/Resources/spook.1` and README examples. [Regenerate the reference](Documentation/README.md#edit-a-guide) with the rebuilt CLI. Use fictitious hostnames and addresses in examples. Exclude credentials, provisioning profiles, guest images and personal logs. Follow the [code of conduct](CODE_OF_CONDUCT.md).

## Decisions and responsibilities

Spooky Labs maintains Spooktacular. Propose behavior changes in an issue or discussion. Contributors describe compatibility, risks and tests in the pull request. Maintainers resolve disagreements in the discussion, record the decision and merge through a pull request after required checks pass. A maintainer can author and merge a change. Independent review is encouraged for changes to signing, the installer, XPC and credentials.

Maintainers triage reports and review code. Repository administrators manage permissions, branch rules and recovery. Release maintainers control version tags, verify release checks and coordinate fixes through the [security policy](SECURITY.md). One person may fill several roles. Do not put credentials or recovery codes in an issue.

## Swift conventions

Follow the [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/). Use ASCII identifiers, upper camel case for type names and lower camel case for values and functions. Handle throwing calls explicitly and keep assignment out of expressions. Run `ruby .github/scripts/check-swift-style.rb` with the supported toolchain. CI uses Swift Format to check those rules. Reviewers check API clarity and documentation.

## Security and testing

SwiftPM treats compiler warnings as errors in SpookCore and SpookTests. Resolve new warnings before merging or explain the exception in the pull request and track follow-up work. Review CodeQL and test failures. Report potential vulnerabilities privately, including issues found during static analysis and sanitizer runs. Follow the [disclosure timeline](SECURITY.md#coordinated-vulnerability-disclosure) for confirmed issues. See the [OpenSSF evidence guide](Documentation/Compliance/OpenSSF.md) for the checks and their limits.

Use `swift test --filter EnvironmentTests` to run one suite. In Xcode, filter by the Swift Testing tags `storage` or `concurrency` to follow a behavior across suites. CLI tests start with `testCLI()` and supply the transports they expect. Keep each case independent so it can run in parallel.

The daemon tests use an anonymous XPC listener and simulated guest runtimes. The [two-volume APFS test](Documentation/Testing/EC2Storage.md#reproduce-the-local-storage-tests) requires separate disposable disk images and skips by default.

Registry tests use an in-memory transport by default. To exercise real ORAS transfers, start a disposable HTTP registry bound only to `127.0.0.1` and install [ORAS](Documentation/Guides/Registry.md#prepare-the-hosts). Run `SPOOK_TEST_REGISTRY_PORT=5000 swift test --filter liveORAS` with its local port. The test pushes a fixture to a randomly named repository, imports it into a second test library and clones it. Discard the registry afterward. The test never starts a VM.

For transfer measurements, run `SPOOK_TEST_OCI_BENCH_PORT=5000 swift test --filter localTransferMatrix` against the same kind of disposable loopback registry. The test pushes a synthetic 1 GiB sparse archive under four randomized repository names and reads it back with 1, 2, 4 and 8 workers. It varies one byte per layer to prevent registry deduplication, verifies the returned digest and compares every restored byte. Run on an idle Mac for timing comparisons. Discard the registry afterward.

For a [parameterized test](https://developer.apple.com/documentation/testing/parameterizedtesting), give each case a meaningful input name so a failure identifies the behavior. Use paired inputs for a scenario and its expected outcome. Use two argument collections when every combination matters, as in the `ps` and `stats` protocol checks. When a refusal protects a VM, assert the specific error and inspect the VM or files afterward.

The first-boot tests run the staged job in a temporary directory. `ruby .github/scripts/check-examples.rb` exercises both runner scripts with a simulated user switch and local download fixtures. Keep host credentials and real installer commands out of these fixtures. Verify privileged operations and actual guest startup separately with the [EC2 Mac checklist](Documentation/Testing/EC2Retest.md).

The parser property test exercises 256 generated examples across CLI arguments, user-data payloads, XPC requests and machine records. These tests run in memory without starting guests or running guest scripts. The weekly and release-tag jobs run them under AddressSanitizer with a new seed. To reproduce a failing batch, substitute the GitHub Actions run ID or the seed printed by Swift Testing.

```sh
SPOOK_TEST_SEED=444 swift test --sanitize=address --filter ParserPropertyTests
```

## Documentation and website

Follow the [website guide](website/README.md) to build the Svelte site, Markdown guides, first-boot diagrams and interactive VM layout. Check keyboard navigation, both color schemes, reduced motion and narrow screens. A verified release triggers a site rebuild. Keep the installer version, package and checksum sourced from the same GitHub release.

For changes to `spook connect`, check the [preview compatibility and enrollment guide](Documentation/Guides/Server.md) and [integration checklist](Documentation/Testing/ServerTesting.md). Keep examples runnable without private credentials. Separate local CLI behavior from features that require preview access.

Run `bash .github/scripts/check-contributor.sh` to check local links, forms, command coverage, artwork and runner examples together. GitHub form illustrations are short, decorative animations. Keep all instructions in selectable text and test with motion disabled.

## Run Fastlane

From the repository root, use `bundle exec fastlane lanes` to list the available lanes. Run `bundle exec fastlane mac build` for an unsigned rehearsal. It checks the installer and verifies CLI help, the manual and completions in a temporary directory. See the [maintainer checklist](Documentation/Reference/Homebrew.md#maintainer-checklist) for signing and publication.

## Prepare release notes

Edit `fastlane/notes.md` in the version PR. Lead with what users can do, then keep the five sections in the existing order. Give each test a starting state, action and expected outcome in the three-column Markdown table. Include a failure case and recovery advice. Keep optional experiments below the table. Link detailed procedures to the release tag, list known limitations and keep private results out of public notes.

Run `bundle exec fastlane mac release_notes` to preview the GitHub Actions and local release descriptions in `build/release-notes/`. Pass `since:TAG` with the preceding release tag in place of `TAG` to review commit subjects. Only the reviewed notes go into the release. GitHub may append its generated changelog. The website uses the published table for its checklist and keeps the full Markdown available. Preserve the verification and installation headings so local builds can omit the CI attestation section.

## Check documentation and examples on Linux or macOS

Use Ruby 3.3, Bundler and Node.js. Run from the repository root.

```sh
bundle install
bash .github/scripts/check-contributor.sh
```

Run `ruby .github/scripts/agent-index.rb` when changing the CLI version or documentation index. Swift tests require macOS. The handbook builds on Linux or macOS with Node.js.
