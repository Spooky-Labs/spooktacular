# ArgumentParser and validation

Test the boundary between a command that parses and a request the service can safely perform.

## Start with a preview

```sh
spook help create
spook --dry-run create dev --cpus 4 --memory 8G
```

The [command tree](Spook.md) supplies flags and help. [Settings](../../Sources/CLI/Settings.swift) supply operator defaults. A create preview can catch incompatible options without creating a disk. It cannot establish whether the daemon can write to a particular volume.

## Exercise both outcomes

For a new option, check one accepted request and one invalid combination. Verify the decoded settings or a specific diagnostic, then assert that a rejected invocation sent no mutation. See [CLI tests](../../Tests/CLI/CLITests.swift) and [parser property tests](../../Tests/CLI/ParserPropertyTests.swift). For storage checks requiring a signed service, follow the [dedicated disk guide](../Guides/IndependentStorage.md).
