#!/bin/bash
# Upload the locally verified artifact before the version tag triggers Actions.
set -euo pipefail
cd "$(dirname "$0")/.."
repo=Spooky-Labs/spooktacular
version=$(sed -n 's/^let spookVersion = "\(.*\)"/\1/p' Shared/Protocol.swift)
[[ $version =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || exit 2
tag="v$version"
head=$(git rev-parse HEAD)
[[ -z $(git status --porcelain) && $head == "$(git ls-remote origin refs/heads/main | cut -f1)" ]] ||
    { echo "Commit and push reviewed source to main first."; exit 1; }
cd build/release
zip="Spooktacular-$version-macos-arm64.zip"
shasum -a 256 -c "$zip.sha256"
digest=$(shasum -a 256 "$zip" | cut -d' ' -f1)
if [[ ${1:-} == --check ]]; then exit 0; fi
git tag -a "$tag" -m "Spooktacular $tag" -m "SHA256 $digest" "$head"
gh release create "$tag" --draft --target "$head" --repo "$repo" \
    --title "Spooktacular $tag" --notes-file ../../fastlane/notes.md "$zip" "$zip.sha256"
git push origin "refs/tags/$tag"
