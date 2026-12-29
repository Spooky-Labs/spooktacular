# Command reference

Look up the arguments, options and defaults for the CLI. Compare them with the help on your installed host before changing automation.

Use `spook help create` for local help or `man spook` for operational notes. For automation, `--no-input`, `--json` and `CI=true` disable CLI prompts. To access a guest with your own client, see [Connect from CI or an EC2 Mac](../Guides/GuestAccess.md).

## Defaults and previews

Check `spook config list` on the operator account. For creation settings, explicit flags take precedence over environment variables, the selected profile, saved defaults and built-in values, in that order. CPU count, memory, disk size and login name support profiles. Use `defaults.user` for the default guest login.

`--dry-run` previews supported changes. It does not reserve space or prove service access to a volume. For example, `spook --dry-run create dev` checks client arguments, while a storage move preview also queries the daemon. See [Deploy on AWS EC2 Mac](../Guides/AWS.md) for the checks to run before using a separate volume.

## Use a second Mac

Use [registry commands](../Guides/Registry.md) to distribute a VM template without a server. For the private [Server preview](../Guides/Server.md), `spook connect` streams inventory and handles approved work. CLI creation profiles supply defaults for local commands. The connector’s [launch profiles](../Guides/LaunchTemplates.md) separately authorize specific templates on that Mac.

## Match the installed CLI

```sh
spook --version
spook service status
spook help create
```

Use the [migration table](../Guides/Migration.md) if your scripts expect guest commands such as `spook exec`. The [generated help](GeneratedCommands.md) comes from the executable. Contributors can follow the [parser declarations](../Architecture/Spook.md) and [CLI dispatch](../Architecture/CLI.md).
