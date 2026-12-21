# Guest environments

Spooktacular runs installation steps and checks inside a new or running guest. Fresh guests set up their own accounts. A clone of a provisioned VM inherits the accounts, credentials and SSH host keys on its source disk. See [guest identity and key rotation](../Documentation/SpookCore.docc/GuestAccess.md#give-each-build-guest-its-own-identity). This catalog contains software recipes. Supply your own operating system and connect the installed application to your account after setup.

| Recipe | Guest | Installed software | Next step |
| --- | --- | --- | --- |
| [GitHub Runner](github-runner.json) | macOS 27 on Apple silicon | Actions Runner 2.339.1 in `~/actions-runner` | [Register the runner](https://docs.github.com/en/actions/how-tos/manage-runners/self-hosted-runners/add-runners) |
| [GitLab Runner](gitlab-runner.json) | macOS 27 on Apple silicon | GitLab Runner 19.7.0 in `~/bin` | [Register and configure a signed-in user session](https://docs.gitlab.com/runner/install/osx/) |
| [OpenClaw](openclaw.json) | ARM64 Linux with glibc, curl, xz, tar and sha256sum | Node 24.24.0 and OpenClaw 2026.12.13 in `~/openclaw-runtime` | Add `~/openclaw-runtime/bin` to PATH and [onboard the gateway](https://docs.openclaw.ai/start/setup) |

These installers expect fresh accounts and outbound HTTPS. Runners still need the development tools required by your jobs. Install Xcode separately if needed. Never include registration tokens, private keys, channel state or passwords in a recipe. Use trusted workloads. Separate subnets alone do not isolate guests from host services.

The bundled recipes make an HTTPS HEAD request from the guest to each download endpoint before installation. Each attempt allows up to 25 seconds and follows only HTTPS redirects. The v0.5.7 recipes retry transient DNS, connection, timeout and selected HTTP failures up to three times, waiting 1, 2 and 4 seconds. Allow up to about 107 seconds per endpoint. A certificate failure or HTTP 403 stops the check immediately. OpenClaw also checks the npm registry. A proxy that blocks HEAD can fail this check even when GET works. If a check fails, review the endpoint and [EC2 networking](../docs/ec2-retest.md#ec2-networking). Custom recipes control their own network access.

These recipes use SSH to run steps inside the guest. For a single trusted first-boot script without SSH, see [Prepare a Mac before it boots](../README.md#first-boot). A recipe JSON file cannot be used as a Bash script.

## Start from a release

Download a resolved JSON file and `environments.sha256` from the [same release](https://github.com/Spooky-Labs/spooktacular/releases/latest). Check the file and review its commands. Local JSON is trusted code. Install with an existing key pair available to OpenSSH on a trusted VM network.

```sh
grep '  github-runner.json$' environments.sha256 | shasum -a 256 -c -
spook environment inspect github-runner.json
spook environment run github-runner.json --name build --ssh-key ~/.ssh/id_ed25519.pub
```

For CI add `--password-stdin` and pipe the guest password from your secret provider. For an existing running guest with trusted key-based SSH, use `spook environment apply build github-runner.json`. A failed setup leaves the VM running. Inspect it before retrying. Reapplying an installer can fail if it already created files.

On Linux, supply a bootable ARM64 EFI raw disk configured for public-key SSH. Supply the guest's verified SSH server public key from the disk owner for this first connection. The CLI pins this key only during setup.

```sh
spook environment run openclaw.json --name assistant --user ubuntu \
  --image ubuntu.raw --host-key ssh_host_ed25519_key.pub
```

## Validate in an editor

Map the [v1 JSON Schema](https://spooktacular.io/schemas/environment-v1.schema.json) in VS Code workspace settings. Adjust the patterns to match your own recipe folder.

```json
{
  "json.schemas": [{
    "fileMatch": ["/Environments/*.json", "*.spook.json"],
    "url": "https://spooktacular.io/schemas/environment-v1.schema.json"
  }]
}
```

Keep `"schema": 1` in each recipe. The CLI rejects extra fields including `$schema`. A local recipe may include `from`. Use `spook environment build` to resolve parent files and check sizes, cycles, nesting and matching operating systems. The portable schema at `#/$defs/portable` rejects unresolved parent paths. Review every shell command before you run a recipe, including inherited steps.

## Compose your own recipe

Share your example in the [Recipe Showcase](https://github.com/Spooky-Labs/spooktacular/discussions/65). Review any community recipe as untrusted shell code and try it in a disposable guest first.

Place this file beside the [macOS parent](macos-arm64.json) as `tool.json`.

```json
{
  "schema": 1,
  "name": "tool",
  "os": "macos",
  "from": "macos-arm64.json",
  "install": ["mkdir -p \"$HOME/bin\""],
  "check": ["test -d \"$HOME/bin\""]
}
```

Run `spook environment inspect tool.json` to check a recipe without executing commands. In v0.4.5 and later, an error such as `Invalid environment field "install[1]"` identifies the second command. For an unknown field, check its spelling against the schema. Configure `$schema` in the editor settings outside the recipe.

Run `spook environment build tool.json --output portable.json`. Parent files are relative to the child. The CLI resolves up to eight files and writes one self-contained JSON document of up to 1 MiB. All installation steps run parent first, followed by the checks in the same order. Each step uses a separate guest shell with `set -eu`. Keep commands that share shell variables in the same step.

## Signed OCI artifacts

Install the optional registry tools with `brew install oras cosign`. Pull these [public recipes](https://github.com/Spooky-Labs/spooktacular/pkgs/container/spooktacular) without signing in. Authenticate for private repositories. The commands below use the release workflow identity for version 0.5.7.

```sh
ref=ghcr.io/spooky-labs/spooktacular:github-runner-0.5.7
spook environment pull "$ref" --output verified.json
spook environment inspect verified.json
spook run "oci://$ref" --name second --ssh-key ~/.ssh/id_ed25519.pub
```

For a repeatable deployment use the manifest digest instead of a tag, or run the exact file you inspected. The other tags are `gitlab-runner-0.5.7` and `openclaw-0.5.7`. GitHub release files remain available independently of registry access.

Use `spook environment push portable.json REGISTRY/OWNER/NAME:TAG` in a trusted GitHub Actions workflow with registry credentials and OIDC signing permission. The OCI manifest has artifact type `application/vnd.spooktacular.environment.v1` and one JSON layer with the same type suffixed by `+json`. The signer covers the manifest digest. Pull verifies that signature, the layer SHA-256 and the recipe schema. To trust a different workflow explicitly, pass `--identity https://github.com/OWNER/REPO/.github/workflows/FILE.yml@refs/tags/TAG`. The default pins the Spooktacular workflow for the installed CLI version. A signature authenticates the publisher. Review scripts and any software they download before use.

## Keep data separate

Start with a stopped, persistent VM named `dev` and an unused volume name. Check `spook ps -a` first.

```sh
spook volume create workspace --size 16G
spook run dev --volume workspace --share "$HOME/Installers"
spook volume list
```

Use an existing dedicated directory containing only files the guest can read. Service and operator must match. macOS mounts the read-only VirtioFS share automatically. Linux uses the tag `spook`. Compare the guest inventory before and after attachment. Format only the verified new, blank disk. Size alone cannot identify it. Supply attachment flags again on each boot. A data disk can have one active holder. It survives VM deletion and snapshot restore. Back it up separately. Delete only with `spook volume rm workspace --yes` after detaching.

For a stopped VM, `spook disk inspect dev --json` reports capacity, host allocation, and ASIF layer identities. Templates branch from a read-only parent with an independent writable overlay. Existing RAW images remain supported and have no base UUID. APFS can share allocated blocks between clones.
