#!/bin/bash
# Download into a fresh directory. Verify provenance before unpacking or running anything.
set -euo pipefail
repo=Spooky-Labs/spooktacular
tag=${1:-$(gh release view --repo "$repo" --json tagName --jq .tagName)}
[[ $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 1
commit=${2:-$(gh api "repos/$repo/commits/$tag" --jq .sha)}
[[ $commit =~ ^[0-9a-f]{40}$ ]] || exit 1
base="Spooktacular-${tag#v}-macos-arm64"
proof="Spooktacular-${tag#v}.sigstore.json"
artifacts=("$base.zip" github-runner.json gitlab-runner.json openclaw.json)
checksums=("$base.zip.sha256" environments.sha256)
names=$(gh release view "$tag" --repo "$repo" --json assets --jq '.assets[].name')
if [[ ${SPOOK_PACKAGE:-0} == 1 ]] || grep -Fxq "$base.pkg" <<<"$names"; then
  artifacts+=("$base.pkg")
  checksums+=("$base.pkg.sha256")
fi
patterns=()
for file in "${artifacts[@]}" "${checksums[@]}" "$proof"; do
  patterns+=(--pattern "$file")
done
gh release download "$tag" --repo "$repo" "${patterns[@]}"
for file in "${artifacts[@]}"; do
  gh attestation verify "$file" --repo "$repo" --bundle "$proof" \
    --signer-workflow "$repo/.github/workflows/release.yml" \
    --source-ref "refs/tags/$tag" --source-digest "$commit"
done
# Compare only the expected names. Never let a downloaded manifest select local files.
shasum -a 256 github-runner.json gitlab-runner.json openclaw.json | cmp - environments.sha256
for checksum in "${checksums[@]}"; do
  if [[ $checksum != environments.sha256 ]]; then
    shasum -a 256 "${checksum%.sha256}" | cmp - "$checksum"
  fi
done
