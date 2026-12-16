# Accessibility

Spooky Labs aims to keep VM management usable from the keyboard, including through an SSH session to the host. We welcome reports of barriers in the CLI, documentation and download flow.

## Using the CLI

- Run `spook --help` for text instructions and `spook service status` to check the daemon.
- Development builds include `man spook` and text labels for every colored status. Set `NO_COLOR=1` or run `spook --color never ps -a` to disable color.
- Use `spook ps -a --json` or `spook inspect NAME` if column alignment in a narrow terminal or screen reader makes the table hard to follow. For a single address, use `spook ip NAME`.
- On first boot the password prompt hides typed characters. Use a secret manager with `spook run NAME --password-stdin` to supply the first password through standard input.

## Known limitations

The CLI targets macOS 27 or later on Apple silicon. Terminal settings affect text size, contrast and how output is announced. Some commands still use fixed-width tables. Guest login and sudo prompts depend on the guest OS. We have not completed an end-to-end VoiceOver audit.

The [README](README.md) includes text equivalents for the terminal illustration and architecture diagram. The [quick start](https://spooky-labs.github.io/spooktacular/) presents commands as selectable text.

## Report a barrier

[Open an issue](https://github.com/Spooky-Labs/spooktacular/issues/new?template=accessibility.yml) with the command or page, what you expected, and what prevented you from continuing. If relevant, include the terminal, browser or assistive technology you used. Omit private information and credentials. For sensitive security findings, follow the [security policy](SECURITY.md).
