# Spook command tree

Start with [the root command](../Sources/CLI/Arguments.swift) to find a subcommand, its shared options and its help text.

## Find the right declaration

- [Guest arguments](../Sources/CLI/Arguments/GuestArguments.swift) cover VM creation and lifecycle.
- [Library arguments](../Sources/CLI/Arguments/LibraryArguments.swift) describe images, snapshots and templates.
- [Storage arguments](../Sources/CLI/Arguments/StorageArguments.swift) cover disk placement and volumes.
- [Environment arguments](../Sources/CLI/Arguments/EnvironmentArguments.swift) define recipe operations.
- [Host](../Sources/CLI/Arguments/HostArguments.swift) and [monitoring](../Sources/CLI/Arguments/MonitoringArguments.swift) options describe operator checks and inventory.

## Change a command

Keep the declaration, [dispatch](CLI.md), [manual](../docs/spook.1) and [examples](Commands.md) in sync. Rebuild the executable and regenerate help with `ruby fastlane/cli_reference.rb PATH_TO_SPOOK --write`. Review the diff for changed defaults as well as new flags. See [parser checks](ArgumentParser.md).
