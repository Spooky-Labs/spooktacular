#!/bin/bash
# Download into a fresh directory. Verify provenance before unpacking or running anything.
set -euo pipefail
repo=Spooky-Labs/spooktacular
tag=${1:-$(gh release view --repo "$repo" --json tagName --jq .tagName)}
[[ $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 1
commit=${2:-$(gh api "repos/$repo/commits/$tag" --jq .sha)}
[[ $commit =~ ^[0-9a-f]{40}$ ]] || exit 1
package="Spooktacular-${tag#v}-macos-arm64.pkg"
proof="Spooktacular-${tag#v}.sigstore.json"
gh release download "$tag" --repo "$repo" \
  --pattern "$package" --pattern "$package.sha256" --pattern "$proof"
gh attestation verify "$package" --repo "$repo" --bundle "$proof" \
  --signer-workflow "$repo/.github/workflows/release.yml" \
  --source-ref "refs/tags/$tag" --source-digest "$commit"
# Compare the exact filename and digest without using a downloaded path.
shasum -a 256 "$package" | cmp - "$package.sha256"
