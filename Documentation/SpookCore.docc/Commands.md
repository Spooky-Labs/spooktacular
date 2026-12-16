# Command reference

Look up the arguments, options, and defaults for this version of `spook`.

## Overview

Use `spook help create` for local help or `man spook` for operational notes. For guest commands, put `--` between the VM name and the program to keep its arguments intact.

```shell
spook exec dev -- /usr/bin/sw_vers
```

The build imports these signatures from the same help reference checked against the executable. See ``Spook`` for the parser declarations and ``CLI`` for dispatch.
