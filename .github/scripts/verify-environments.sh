#!/bin/bash
# Run in an unpacked release directory without an authenticated container client.
set -euo pipefail
version=$(./Spooktacular/spook --version | awk '{print $2}')
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
repository=ghcr.io/spooky-labs/spooktacular
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export DOCKER_CONFIG="$work/docker"
mkdir "$DOCKER_CONFIG"
printf '{"auths":{}}\n' > "$DOCKER_CONFIG/config.json"
shasum -a 256 -c environments.sha256
for name in github-runner gitlab-runner openclaw; do
  tag="$repository:$name-$version"
  digest=$(oras resolve "$tag")
  [[ $digest =~ ^sha256:[0-9a-f]{64}$ ]]
  for ref in "$tag" "$repository@$digest"; do
    output="$work/$name-${ref##*[:@]}.json"
    ./Spooktacular/spook environment pull "$ref" --output "$output"
    cmp "$name.json" "$output"
    ./Spooktacular/spook environment inspect "$output"
  done
  if ./Spooktacular/spook environment pull "$repository@$digest" --output "$work/untrusted.json" \
    --identity 'https://github.com/Spooky-Labs/spooktacular/.github/workflows/release.yml@refs/tags/v0.0.0'; then
    echo "Unexpected signer accepted" >&2
    exit 1
  fi
  test ! -e "$work/untrusted.json"
done
