# Working on Spooktacular

## Project map

- `Sources/CLI/` builds the `spook` command-line target. `CLI.swift` routes commands to `Commands/`. Guest access and credential handling live in `Guest/`, terminal formatting in `Output/`, and local transport in `XPCClient.swift`.
- `Sources/Daemon/` builds `spookd` inside the `Spooktacular` app. `XPCService.swift` handles connections, `Manager.swift` owns VM state, and `Virtualization/` contains hardware, disks, restore images, networking and runtime code.
- `Sources/Shared/` belongs to both targets. `Protocol.swift` defines the XPC contract and release version. `Machine.swift` defines the VM records. Keep both ends compatible.
- `Tests/CLI/` and `Tests/Daemon/` exercise both sides through SwiftPM. `Tests/Fixtures.swift` holds shared test data.
- `Service/` holds the installer and entitlements. Preserve the operator UID check, mutual XPC signing checks and per-guest network reservations. Keep passwords out of arguments, logs, fixtures and machine records.

## Xcode

Use Xcode MCP DocumentationSearch for the current Apple guides and API availability. Check the minimum host and guest versions independently. Prefer Apple's public APIs.

Source folders are filesystem-synchronized. Add Swift files directly in the right directory. For project configuration, use Xcode or Apple's `xcrun xcodeproj` (Xcode 27.2+). Inspect `target list` and `group ls` first. Use `xcodebuild -showBuildSettings` to see resolved values. Review the diff before applying any formatting changes.

```sh
xcrun xcprojformatter spooktacular.xcodeproj | diff -u spooktacular.xcodeproj/project.xcproj -
```

## CLI and dependencies

Keep grammar in `Sources/CLI/Arguments.swift`. For CLI changes, update `docs/spook.1` and run `ruby fastlane/cli_reference.rb PATH_TO_SPOOK --write` against the newly built CLI after `swift package resolve`. Commit the generated command reference and notices. Update the SwiftPM and Xcode package locks together. Fastlane checks both locks, the manual and generated shell scripts.

## Verification

- From the repository root, run `bundle install` with Ruby 3.3 and `bundle exec fastlane mac build` to compile both products and check CLI help and version.
- On branches containing `Package.swift`, use Swift Testing through SwiftPM. Run `swift test` or `bundle exec fastlane mac test` for coverage. Cover the CLI and XPC behavior, including failure paths. Keep tests independent of installed services and existing VMs.
- Distinguish simulated guest tests from live checks. Use disposable guests for live work. Check `spook ps -a` first. Never replace a running installation during a build.
- Keep README examples aligned with the latest published CLI. Mark unreleased options clearly. Use Fastlane for distribution and keep signing credentials out of pull requests.
