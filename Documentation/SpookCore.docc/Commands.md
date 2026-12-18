# Command reference

Look up the arguments, options, and defaults for this version of `spook`.

## Overview

Use `spook help create` for local help or `man spook` for operational notes. For guest commands, put `--` between the VM name and the program to keep its arguments intact.

```shell
spook exec dev -- /usr/bin/sw_vers
```

Use `spook exec dev --shell 'sw_vers && id -un'` when the command needs shell syntax. A single quoted string after `--` is a literal program name. For automation, `--no-input`, `--json` and `CI=true` disable CLI prompts. Set up host trust and key authentication before using batch SSH. See <doc:GuestAccess>.

### Defaults and previews

Check `spook config list` on the operator account. For creation settings, explicit flags take precedence over environment variables, the selected profile, saved defaults and built-in values, in that order. CPU count, memory, disk size and login name support profiles. Use `defaults.user` for the default guest login and `defaults.timeout` for the SSH readiness timeout (600 seconds unless overridden).

`--dry-run` previews supported changes. It does not reserve space or prove service access to a volume. For example, `spook --dry-run create dev` checks client arguments, while a storage move preview also queries the daemon. See <doc:AWS> for the checks to run before using a separate volume.

The build imports these signatures from the same help reference checked against the executable. See ``Spook`` for the parser declarations and ``CLI`` for dispatch.
