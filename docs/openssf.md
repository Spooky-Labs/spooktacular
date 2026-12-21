# 🛡️ OpenSSF Best Practices evidence

![](../.github/art/security.svg)

Use this guide to review [Spooktacular’s assessment](https://www.bestpractices.dev/en/projects/18280) against the [Metal Passing criteria](https://www.bestpractices.dev/en/criteria/0). The OpenSSF listing shows the current certification status. The [Scorecard report](https://scorecard.dev/viewer/?uri=github.com/Spooky-Labs/spooktacular) measures separate automated checks.

Spooktacular earned the Passing badge. The [Silver review](silver.md) tracks evidence, gaps and work that needs maintainer confirmation.

## Project details

| Field | Suggested entry |
| --- | --- |
| Name | Spooktacular |
| Description | Run macOS and Linux virtual machines on Apple Silicon from the command line. Create guests, automate setup, manage storage and run isolated build jobs with Apple’s Virtualization framework. |
| Website | https://spooktacular.io |
| Repository | https://github.com/Spooky-Labs/spooktacular |
| License | MIT |
| Implementation languages | Swift, Shell, Ruby, JavaScript |

## Evidence by section

Open a linked file on GitHub and copy its URL when the form requests evidence. Use the current release and check dates before submitting. The criteria in the final section require a maintainer’s judgment.

### Basics

- `description_good`, `documentation_basics`, `documentation_interface`, `english`, `sites_https`. The [English quick start](../README.md), [command reference](commands.md) and [HTTPS website](https://spooktacular.io/) describe installation, host requirements and usage.
- `interact`, `discussion`, `contribution`, `contribution_requirements`. The [contribution guide](../CONTRIBUTING.md) covers changes and tests. [Discussions](https://github.com/Spooky-Labs/spooktacular/discussions) and [issues](https://github.com/Spooky-Labs/spooktacular/issues) provide public feedback channels.
- `floss_license`, `floss_license_osi`, `license_location`. The [root license](../LICENSE) uses the [OSI-approved MIT license](https://opensource.org/license/mit).
- `maintained`. Review the dates of [recent changes](https://github.com/Spooky-Labs/spooktacular/commits/main/) and [releases](https://github.com/Spooky-Labs/spooktacular/releases).

### Change control

- `repo_public`, `repo_track`, `repo_interim`, `repo_distributed`. The [public Git repository](https://github.com/Spooky-Labs/spooktacular) includes commit history and changes between releases.
- `version_unique`, `version_semver`, `version_tags`, `release_notes`. Compare the [CLI version](../Sources/Shared/Protocol.swift), [version tags](https://github.com/Spooky-Labs/spooktacular/tags) and [release notes](https://github.com/Spooky-Labs/spooktacular/releases). Confirm that compatibility decisions follow the stated versioning practice.
- `release_notes_vulns`. Cross-check the [advisory history](https://github.com/Spooky-Labs/spooktacular/security/advisories) with the release notes. If no vulnerabilities were publicly known, explain that when selecting N/A.

### Reporting

- `report_process`, `report_tracker`, `report_archive`. [Support](../SUPPORT.md) links to a [searchable issue history](https://github.com/Spooky-Labs/spooktacular/issues?q=is%3Aissue) including closed reports.
- `vulnerability_report_process`, `vulnerability_report_private`. The [security policy](../SECURITY.md) explains [private reporting](https://github.com/Spooky-Labs/spooktacular/security/advisories/new), response targets and disclosure.
- `report_responses`, `enhancement_responses`, `vulnerability_report_response`. Check actual response dates for public reports and private submissions using the review windows below.

### Quality

- `build`, `build_common_tools`, `test`, `test_invocation`, `test_continuous_integration`. The [local build instructions](../CONTRIBUTING.md) use Xcode, SwiftPM and [Fastlane](../fastlane/Fastfile). The [CI workflow](../.github/workflows/release.yml) runs Swift Testing on macOS.
- `build_floss_tools`. The full build requires Apple’s proprietary SDK and Xcode. Explain this dependency when recording the exception to the recommendation.
- `test_policy`, `tests_documented_added`, `tests_are_added`. See the [test policy](../CONTRIBUTING.md), [pull request checklist](../.github/PULL_REQUEST_TEMPLATE.md), [CLI tests](../Tests/CLI/CLITests.swift), [daemon tests](../Tests/Daemon/DaemonTests.swift) and [recipe validation change](https://github.com/Spooky-Labs/spooktacular/pull/64).
- `test_most`, `warnings`, `warnings_fixed`, `warnings_strict`. The [Swift package](../Package.swift) treats warnings as errors in the core and test targets. Check coverage and compiler diagnostics for the assessed commit. The [contribution guide](../CONTRIBUTING.md) requires warning review. Test counts alone cannot establish branch coverage.

### Security

- `crypto_published`, `crypto_call`. The [registry client](../Sources/CLI/Environments/Registry.swift) uses CryptoKit SHA-256 and Cosign. [Public-key validation](../Sources/CLI/Guest/Credentials.swift) uses local `ssh-keygen`. Operators manage remote sessions independently.
- `crypto_password_storage`, `crypto_random`. Review [credential handling](../Sources/CLI/Guest/Credentials.swift), [guest setup](../Sources/Daemon/Virtualization/GuestSession.swift) and [stored VM fields](../Sources/Shared/Machine.swift). Guest accounts belong to the guest OS. The seeded generator in the parser tests only produces synthetic inputs.
- `delivery_mitm`, `delivery_unsigned`. [Installation](homebrew.md) uses HTTPS, checksums and Developer ID verification. [Build provenance](../SECURITY.md#verify-a-download) binds CI artifacts to a workflow and tag. [OCI verification](../Environments/README.md#signed-oci-artifacts) checks signed manifest digests.

### Analysis

- `static_analysis`, `static_analysis_common_vulnerabilities`, `static_analysis_often`. Check successful [CodeQL runs](https://github.com/Spooky-Labs/spooktacular/actions/workflows/codeql.yml) by language and commit. The scan covers Actions, Ruby and JavaScript. [GitHub excludes Swift 6.4 and Xcode 27 from traced analysis](https://blog.github.com/changelog/2026-10-19-codeql-changes-for-macos-27-xcode-27-and-swift-6-4/). Review the [workflow triggers](../.github/workflows/codeql.yml) for the actual frequency.
- `dynamic_analysis`, `dynamic_analysis_enable_assertions`, `dynamic_analysis_unsafe`. [Generated parser cases](../Tests/CLI/ParserPropertyTests.swift) use Swift Testing assertions. The [weekly job](../.github/workflows/parser-tests.yml) and the [release workflow](../.github/workflows/release.yml) run these cases under AddressSanitizer. Coverage is limited to those code paths. Check the tagged run before claiming release coverage.
- `static_analysis_fixed`, `dynamic_analysis_fixed`. The [security policy](../SECURITY.md) sets targets. Verify remediation records separately.

## Maintainer checks before submission

1. Review public bugs and enhancement requests opened 2–12 months ago. For private reports received in the last six months, check whether each initial response took at most 14 days. Keep private details off the form.
2. Confirm that at least one primary developer understands secure design (`know_secure_design`) and common implementation errors (`know_common_errors`). Give examples based on actual experience.
3. Review the supported SSH and TLS defaults, signing requirements and deployments for `crypto_floss`, `crypto_keylength`, `crypto_working`, `crypto_weaknesses` and `crypto_pfs`. An installed dependency alone cannot establish these properties.
4. Check outstanding advisories, dependency and secret alerts, and actual remediation dates for `vulnerabilities_fixed_60_days`, `vulnerabilities_critical_fixed` and `no_leaked_credentials`. Review static and dynamic findings before confirming fixes.
5. Save uncertain answers as unknown. Use N/A only when the criterion allows it and the explanation fits. Revisit the assessment when the release process or supported platforms change.
