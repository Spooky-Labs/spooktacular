# Working on Spooktacular

## Project map

- `MyTool/` builds the `spook` CLI. The Xcode target is `MyTool`.
- `Daemon/` builds `spookd` inside the background app. The scheme is `Spooktacular`. One system LaunchDaemon runs under an unprivileged account and owns the live VMs.
- `Shared/Protocol.swift` belongs to both targets. Keep CLI requests and daemon replies compatible. Check both ends when changing a command.
- `Service/` holds the installer and entitlements. Preserve the operator UID check, mutual XPC signing checks and per-guest network reservations. Keep passwords out of arguments, logs, fixtures and machine records.

## Xcode

Use Xcode MCP DocumentationSearch for the current Apple guides and API availability. Check the minimum host and guest versions independently. Prefer Apple's public APIs.

Source folders are filesystem-synchronized. Add Swift files directly in the right directory. For project configuration, use Xcode or Apple's `xcrun xcodeproj` (Xcode 27.2+). Inspect `target list` and `group ls` first. Use `xcodebuild -showBuildSettings` to see resolved values. Review the diff before applying any formatting changes.

```sh
xcrun xcprojformatter spooktacular.xcodeproj | diff -u spooktacular.xcodeproj/project.xcproj -
```

## Verification

- From the repository root, run `bundle install` with Ruby 3.3 and `bundle exec fastlane mac build` to compile both products and check CLI help and version.
- On branches containing `Package.swift`, use Swift Testing through SwiftPM. Run `swift test` or `bundle exec fastlane mac test` for coverage. Cover the CLI and XPC behavior, including failure paths. Keep tests independent of installed services and existing VMs.
- Distinguish simulated guest tests from live checks. Use disposable guests for live work. Check `spook ps -a` first. Never replace a running installation during a build.
- Keep README examples aligned with the latest published CLI. Mark unreleased options clearly. Use Fastlane for distribution and keep signing credentials out of pull requests.
