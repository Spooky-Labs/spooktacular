# Contributing to Spooktacular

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

Keep the pull request focused on a single behavior. Describe the command you tried, the expected result and the check you ran. Add automated tests for new functionality and regression tests for bug fixes. Exercise success and failure paths. Run `swift test` from the repository root. Identify any live VM checks separately.

Update CLI help and README examples when a command changes. Use fictitious hostnames and addresses in examples. Exclude credentials, provisioning profiles, guest images and personal logs. Follow the [code of conduct](CODE_OF_CONDUCT.md).

## Decisions and responsibilities

Spooky Labs maintains Spooktacular. Propose behavior changes in an issue or discussion. Contributors describe compatibility, risks and tests in the pull request. Maintainers resolve disagreements in the discussion, record the decision and merge through a pull request after required checks pass. A maintainer can author and merge a change. Independent review is encouraged for changes to signing, the installer, XPC and credentials.

Maintainers triage reports and review code. Repository administrators manage permissions, branch rules and recovery. Release maintainers control version tags, verify release checks and coordinate fixes through the [security policy](SECURITY.md). One person may fill several roles. Do not put credentials or recovery codes in an issue.

## Swift conventions

Follow the [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/). Use ASCII identifiers, upper camel case for type names and lower camel case for values and functions. Handle throwing calls explicitly and keep assignment out of expressions. Run `ruby .github/scripts/check-swift-style.rb` with the supported toolchain. CI uses Swift Format to check those rules. Reviewers check API clarity and documentation.

## Security and testing

SwiftPM treats compiler warnings as errors in SpookCore and SpookTests. Resolve new warnings before merging or explain the exception in the pull request and track follow-up work. Review CodeQL and test failures. Report potential vulnerabilities privately, including issues found during static analysis and sanitizer runs. Follow the [disclosure timeline](SECURITY.md#coordinated-vulnerability-disclosure) for confirmed issues. See the [OpenSSF evidence guide](docs/openssf.md) for the checks and their limits.

Use `swift test --filter ReadinessTests` to run one suite. In Xcode, filter by the Swift Testing tags `guestSSH`, `storage` or `concurrency` to follow a behavior across suites. CLI tests start with `testCLI()` and supply the transports or guest operations they expect. Keep each case independent so it can run in parallel.

The daemon tests use an anonymous XPC listener and simulated guest runtimes. The [two-volume APFS test](docs/ec2-storage.md#reproduce-the-local-storage-tests) requires separate disposable disk images and skips by default.

The default Swift suite exercises 256 generated examples across CLI arguments, recipes, OCI manifests, XPC requests and machine records. These tests run in memory without starting guests or executing recipe steps. The weekly and release-tag jobs run them under AddressSanitizer with a new seed. To reproduce a failing batch, substitute the GitHub Actions run ID or the seed printed by Swift Testing.

```sh
SPOOK_TEST_SEED=444 swift test --sanitize=address --filter ParserPropertyTests
```

## Documentation and website

Follow the [website guide](website/README.md) to build the Svelte site, DocC pages, first-boot diagrams and interactive VM layout. Check keyboard navigation, both color schemes, reduced motion and narrow screens. A verified release triggers a site rebuild. Keep the installer version, package and checksum sourced from the same GitHub release.

```sh
ruby .github/scripts/check-docs.rb
node --check website/scripts/prepare.mjs
node --check website/scripts/integrate.mjs
```

## Prepare release notes

Edit `fastlane/notes.md` in the version PR. Lead with what users can do, then keep the five sections in the existing order. Give each test a starting state, action and expected outcome in the three-column Markdown table. Include a failure case and recovery advice. Keep optional experiments below the table. Link detailed procedures to the release tag, list known limitations and keep private results out of public notes.

Run `bundle exec fastlane mac release_notes` to preview the GitHub Actions and local release descriptions in `build/release-notes/`. Pass `since:v0.5.4` with the preceding tag to review commit subjects. Only the reviewed notes go into the release. GitHub may append its generated changelog. The website uses the published table for its checklist and keeps the full Markdown available. Preserve the verification and installation headings so local builds can omit the CI attestation section.

## Check documentation and recipes on Linux or macOS

Use Ruby 3.3, Bundler and Node.js. Run from the repository root.

```sh
bundle install
bash .github/scripts/check-contributor.sh
```

Run `ruby .github/scripts/agent-index.rb` when changing the CLI version or documentation index. Keep recipe cases in `Environments/tests/validation.json` aligned with the Swift decoder. Full Swift tests and DocC use the macOS SDK.
