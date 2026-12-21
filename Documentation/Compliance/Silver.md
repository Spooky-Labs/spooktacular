# 🔎 OpenSSF Silver review

![](../../.github/art/review.svg)

Spooktacular earned [Passing](https://www.bestpractices.dev/en/projects/18280). This is a working review of all 55 [Silver criteria](https://www.bestpractices.dev/en/criteria/1). Each row groups related checks. Evidence links help a maintainer verify an answer. An open item needs further work or a documented reason for an allowed exception.

## Release and recovery priorities

1. Rehearse a handoff with a second authorized maintainer. Record whether releases, website and security reporting can be restored within a week without the primary maintainer.
2. Measure statement coverage across the product. CI reports SwiftPM line coverage for measured source files. It excludes uninstrumented code and cannot establish the 80% statement requirement. Reconcile the measured files with both Xcode targets.
3. Review six months of bug fixes against regression tests and record the numerator and denominator. Keep this inventory current with each release.
4. Compare two clean builds at the same commit. Track generated files, unsigned binaries, toolchain versions, signatures and notarization separately. Verify the install locations and supported build settings.

## Project and reporting

| Criteria | Evidence and next check |
| --- | --- |
| `achieve_passing`, `documentation_achievements` | The [README](../../README.md) and [site](https://spooktacular.io/) link the public assessment. |
| `contribution_requirements`, `governance`, `roles_responsibilities`, `code_of_conduct` | Read the [decision process](../../CONTRIBUTING.md#decisions-and-responsibilities) and [conduct policy](../../CODE_OF_CONDUCT.md). |
| `dco` | Open. No mandatory contributor sign-off process. |
| `access_continuity`, `bus_factor` | Open. Follow the [recovery procedure](../../SECURITY.md#maintainer-response-and-recovery) and verify independent access. |
| `documentation_roadmap`, `documentation_architecture`, `documentation_security` | See the [priorities](../../ROADMAP.md), [architecture diagram](../../README.md) and [trust boundaries](../../SECURITY.md#trust-boundaries). |
| `documentation_quick_start`, `documentation_current` | Test the [quick start](../../README.md) against the latest release. [Contributor checks](../../.github/scripts/check-contributor.sh) cover links, scripts, examples and metadata. |
| `accessibility_best_practices`, `internationalization` | Review [accessibility guidance](../../ACCESSIBILITY.md) with a keyboard and screen reader. Localization of the English CLI remains open. |
| `sites_password_security` | The project site is static. Check the scope of third-party GitHub authentication before claiming an exception. |
| `maintenance_or_update`, `report_tracker` | Check [upgrade instructions](../Reference/Homebrew.md), the [support policy](../../SECURITY.md) and [issue tracker](https://github.com/Spooky-Labs/spooktacular/issues). |
| `vulnerability_response_process`, `vulnerability_report_credit` | Verify the [disclosure policy](../../SECURITY.md#coordinated-vulnerability-disclosure) against resolved cases over the last year, including any requests for anonymity. |

## Quality

| Criteria | Evidence and next check |
| --- | --- |
| `coding_standards`, `coding_standards_enforced` | [Swift conventions](../../CONTRIBUTING.md#swift-conventions) and [automated rules](../../.github/scripts/check-swift-style.rb). Review non-Swift changes manually. |
| `build_standard_variables`, `build_preserve_debug`, `build_non_recursive`, `build_repeatable` | Review the [package](../../Package.swift) and [Fastlane build](../../fastlane/Fastfile). Verify overrides, debug symbols and independent rebuilds. |
| `installation_common`, `installation_standard_variables`, `installation_development_quick` | Test the [cask and package](../Reference/Homebrew.md) and [developer build](../../CONTRIBUTING.md#build-locally) on a clean machine. The signed package expects fixed system paths. |
| `external_dependencies`, `dependency_monitoring`, `updateable_reused_components`, `interfaces_current` | Inspect [Swift](../../Package.resolved), [Ruby](../../Gemfile.lock), [Dependabot](../../.github/dependabot.yml) and [dependency review](../../.github/workflows/dependency-review.yml). Check bundled code, system tools and runner downloads separately. |
| `automated_integration_testing`, `warnings_strict` | [Build and test workflow](../../.github/workflows/release.yml) runs on pull requests and main. Verify warnings settings in [SwiftPM](../../Package.swift) and Xcode independently. |
| `test_policy_mandated`, `tests_documented_added` | [Contribution guide](../../CONTRIBUTING.md) and [pull request checklist](../../.github/PULL_REQUEST_TEMPLATE.md) require tests for new behavior. |
| `regression_tests_added50`, `test_statement_coverage80` | Open. Complete the history review and product measurement above. See the [line report](../../.github/scripts/coverage.rb) for the scope of the current metric. |

## Security and analysis

| Criteria | Evidence and next check |
| --- | --- |
| `implement_secure_design`, `input_validation`, `assurance_case`, `hardening` | Check the [trust boundaries](../../SECURITY.md#trust-boundaries), [parser tests](../../Tests/CLI/ParserPropertyTests.swift) and [live retests](../Testing/EC2Retest.md). Verify effective hardening on distributed binaries and review residual risks. |
| `crypto_weaknesses`, `crypto_algorithm_agility`, `crypto_credential_agility` | Review [credential handling](../../Sources/CLI/Guest/Credentials.swift) and [package verification](../../SECURITY.md#verify-a-download). Exercise rotation and document algorithm constraints. |
| `crypto_used_network`, `crypto_tls12`, `crypto_certificate_verification`, `crypto_verification_private` | Check each outbound client, including external tools and redirects. Verify failure on untrusted certificates before credentials are sent using synthetic local fixtures. |
| `signed_releases`, `version_tags_signed` | [Verify downloads](../../SECURITY.md#verify-a-download) against Apple signatures and CI provenance. Separately confirm cryptographically signed Git tags. Tag protection alone cannot establish this. |
| `static_analysis_common_vulnerabilities`, `dynamic_analysis_unsafe` | [CodeQL](../../.github/workflows/codeql.yml) scans Actions, Ruby and JavaScript daily and on changes. [Sanitizer tests](../../.github/workflows/parser-tests.yml) exercise Swift parser paths. Review [analysis limits](OpenSSF.md) and remaining Swift coverage before certification. |
