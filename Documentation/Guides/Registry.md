# Share a VM template through an OCI registry

Publish one template, then use its digest to create independent VMs on other Macs. Use matching v0.11.1 builds of `spook` and `spookd` on each host.

## Prepare the hosts

Use a private registry repository you control. Give the publishing Mac read and write access so it can check for existing layers before uploading. Receiving Macs need read access. Use a registry with a trusted TLS certificate. Confirm you have permission to distribute everything on the guest disk. Allow space for a temporary archive on each Mac and the imported template in the receiving Mac’s library.

Run these commands as the Spooktacular operator on each Mac. Substitute your registry host for `registry.example.org` throughout this guide.

```sh
spook service status
spook image push --help
brew install oras
oras version
oras login registry.example.org
```

Use ORAS 1.3 or later. If it lives outside the standard Homebrew paths, set `SPOOK_ORAS_PATH` to the absolute path of the trusted executable. ORAS can use existing Docker credentials. For automation, pipe a short-lived token from your secret manager into [`oras login`](https://oras.land/docs/commands/oras_login/) with `-u USER --password-stdin registry.example.org`. Keep credentials out of image names, guest scripts and command arguments.

Choose credentials for the registry that will store the template.

| Registry | How the operator signs in |
| --- | --- |
| [GitHub Container Registry](https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry) | Use a classic personal access token with the appropriate package scopes or a GitHub Actions job token with access to the package. |
| [Amazon ECR](https://docs.aws.amazon.com/AmazonECR/latest/userguide/registry_auth.html) | Use the ECR credential helper or pipe `aws ecr get-login-password` for the repository’s region to ORAS with username `AWS`. |
| [Google Artifact Registry](https://docs.cloud.google.com/artifact-registry/docs/docker/authentication) | Configure a Docker credential helper for the repository’s regional hostname under the operator account. |

## Publish a clean macOS template

On the publishing Mac, choose unused names and a new tag. Leave the seed stopped. Capture it before the first boot and before adding public keys or user data. The first argument to `image push` is the **template name**. The source VM must be persistent and have a recorded instance ID.

```sh
spook create seed
spook template create clean --from seed
spook image push clean registry.example.org/team/build:v1 --json > image.json
cat image.json
```

Check that the command succeeded. The `reference` field identifies the repository and the exact manifest digest, for example `registry.example.org/team/build@sha256:…`. Share the complete `image.json` through a trusted channel, such as your reviewed CI configuration. A digest verifies the downloaded content. It does not tell you who published it.

Pushing to a mutable tag can replace its previous target. Spooktacular publishes the manifest last. If that step times out, check the tag in your registry before retrying. The registry may already have accepted it.

## Create a VM on a second Mac

On the receiving Mac, open the directory containing the approved `image.json`. Review the registry and repository before using them. These commands read the full digest reference, cache the template and make a disposable clone.

```sh
image=$(/usr/bin/plutil -extract reference raw -o - image.json)
spook image pull "$image" --json
spook create worker --from "$image" --ephemeral
spook inspect worker
```

Check that `machine.imageDigest` matches the publisher’s `digest` and that the VM is stopped. A default shared clone gets its own instance ID, MAC address and network reservation. OCI templates carry no network grants. Choose the [network mode](GuestAccess.md#choose-a-guest-network) on the destination Mac. A macOS clone also gets a new virtual Mac identifier. Start it with `spook run worker` and set the initial password. Collect any output before shutting it down. Run `spook stop worker` to request shutdown. macOS may ask you to confirm inside the guest. Check `spook ps -a` again after shutdown completes. The ephemeral guest and its local data disappear, and the imported template remains available.

You can skip the separate pull. For example, `spook create dev --from "$image"` downloads the template if necessary and creates a persistent guest. Use `--dry-run` to check command arguments without contacting the registry. For a fresh macOS template, add [first-boot files](GuestAccess.md) when creating the clone.

## Choose a tag or a digest

- **Follow a tag** with `spook image pull registry.example.org/team/build:v1`. Spooktacular contacts the registry each time because the tag can change.
- **Pin a digest** to keep every host on one approved build. Repeating `spook image pull "$image" --json` after the first import should report `cached` as true, even offline.
- **Identify a local copy** with the `template` and `instanceID` fields from the pull. The UUID belongs to that Mac’s copy. For a registry reference, omit `--if-source-instance`. Spooktacular checks the local template identity automatically when cloning.

## Use the image in a Server launch profile

Spooktacular can populate the template cache when `spook connect` starts. In the Mac operator’s `profiles.json`, use `image` instead of `source` and `instance`. Replace the example digest with the exact `reference` from your build. Match the guest OS and disk capacity.

```json
{
  "mac-ci": {
    "kind": "launch", "os": "macos", "diskGiB": 64,
    "image": "registry.example.org/team/build@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
  }
}
```

Restart the idle connector after changing the file. It resolves each digest once before advertising capacity. An uncached image requires ORAS and registry access in the connector’s environment. A failed import blocks startup. Check storage, credentials and the digest before retrying. An existing verified template works offline. A replacement gets a new local instance ID, so restart the connector before cloning it.

For a manual import, run `spook image pull "$image" --json`. Set `source` to `template` and `instance` to `instanceID` from that Mac. This remains the way to use an explicitly selected local copy. Agent profiles always refer to an existing VM. See [launch profiles](LaunchTemplates.md).

## Check an image before a large download

Run `spook image inspect "$image" --json` to read the manifest and configuration. Compare the returned digest to the one approved by the publisher. `archiveBytes` is the logical size of the temporary archive. `uniqueLayerBytes` counts each distinct compressed or raw blob once, before subtracting cache hits. Inspection does not verify the disk contents or guarantee that the VM can boot on this Mac.

## Tune transfers and resume a pull

Spooktacular processes up to two layers at a time by default. Set `SPOOK_OCI_CONCURRENCY` to a whole number from 1 to 8 to change the limit. Try 1 on a Mac with limited memory. Compare 2 and 4 on a high-latency link. Each worker can hold a 128 MiB layer plus processing buffers. Progress reports logical archive throughput, including sparse regions and cache hits. The estimated time covers the layer transfer, excluding export and import. Use `--json` for scripts.

Transient failures such as timeouts, throttling and selected server errors get up to two retries with increasing delays. A tag write is attempted once. If a pull stops, run it again with the same digest. Completed layers still in the cache are verified and reused. An incomplete layer starts over. On a repeated push, the CLI re-reads the export and ORAS can skip blobs the registry already has.

## Reuse downloads across image versions

The imported template is enough for repeated launches of the same digest. If you regularly pull related images or need to retry a transfer, you can also keep verified chunks on the operator’s Mac. For example, to allow up to 20 GiB for chunks, run the following before pulling.

```sh
export SPOOK_OCI_CACHE_GIB=20
spook image pull "$image"
```

On a new download, Spooktacular checks each cached chunk against its expected size and SHA-256 digest. It downloads missing or damaged chunks and evicts the least recently used chunks as it writes new ones. A template already in the library requires no download and leaves this cache unchanged.

The operator’s cache defaults to 8 GiB. Set a whole number from 1 to 1024 GiB to change the limit. Cache writes are best effort and may be skipped when space is tight. For a long download, a limit large enough to hold all unique layers gives the best chance of resuming without repeating work.

**Cached chunks can contain private guest data.** Set `SPOOK_OCI_CACHE_GIB=0` before a pull to prevent reuse and storage of chunks. This leaves prior downloads in `~/Library/Caches/com.spooktacular.cli.oci-v1`. Use these commands to check usage, preview removal, then delete only layers unused for seven days.

```sh
spook image cache
spook image prune --older-than-days 7
spook image prune --older-than-days 7 --yes
```

Omit `--older-than-days` to select all cached chunks. Removing chunks keeps imported templates, VM disks, Apple restore images and registry tags intact.

## Review prepared images before sharing

The archive includes the boot disk and its overlays, VM settings, and either the Mac hardware model and auxiliary storage or the Linux EFI variables. It excludes snapshots, separate data disks, host shares and live memory.

Spooktacular’s v1 archive supports up to 1 TiB and seven overlays, leaving room for the clone’s own writable layer. The destination Mac must support the image’s hardware model and resource requirements. Container images and Tart images use different formats and cannot be used directly.

**Publishing copies the guest disk as it stands.** A prepared image can expose signing keys, SSH host keys, accounts, runner registration, scripts or private data to anyone with pull access. Prefer a new, clean seed. Spooktacular requires `--allow-prepared` to publish Linux, an already booted Mac, a template with staged user data or an older template whose staging history is unknown. That flag acknowledges the risk and leaves the contents unchanged. Templates with recorded offline SSH keys are rejected even with the flag.

## Remove a local copy

Use `spook template list` to locate the name returned by the pull. Spooktacular reserves `oci-` followed by the first 48 hexadecimal digits for cached templates and checks the full digest on lookup. After checking that no jobs still need the template, substitute its full name in `spook template rm NAME --yes`. Existing clones and the registry copy remain available. Manage remote tags and retention in your registry.

Without a reference, `spook image pull` still downloads Apple’s latest compatible restore image. `spook image list`, `spook image rm` and `spook system prune` manage those restore images separately.
