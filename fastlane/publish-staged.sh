#!/bin/bash
set -euo pipefail
tag=$GITHUB_REF_NAME
repo=$GITHUB_REPOSITORY
[[ $tag =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 2
version=${tag#v}
zip="Spooktacular-$version-macos-arm64.zip"
digest=$(git tag --list "$tag" --format='%(contents)' | awk '/^SHA256 / {print $2}')
[[ $digest =~ ^[a-f0-9]{64}$ ]] || { echo "staged=false" >> "$GITHUB_OUTPUT"; exit 0; }

release=$(gh api "repos/$repo/releases?per_page=100" | jq -ce --arg tag "$tag" --arg sha "$(git rev-parse HEAD)" \
    '.[] | select(.draft and .tag_name == $tag and .target_commitish == $sha and (.assets | length) == 2)')
id=$(jq -r '.id' <<< "$release")
for file in "$zip" "$zip.sha256"; do
    asset=$(jq -er --arg file "$file" '.assets[] | select(.name == $file) | .id' <<< "$release")
    gh api -H 'Accept: application/octet-stream' "repos/$repo/releases/assets/$asset" > "$file"
done
printf '%s  %s\n' "$digest" "$zip" | cmp - "$zip.sha256"
shasum -a 256 -c "$zip.sha256"
ditto -x -k "$zip" unpacked
app=unpacked/Spooktacular/Spooktacular.app
codesign --verify --deep --strict -R='anchor apple generic and certificate leaf[subject.OU] = "4AM5US9G8B" and identifier "com.spooktacular.app"' "$app"
codesign --verify --strict -R='anchor apple generic and certificate leaf[subject.OU] = "4AM5US9G8B" and identifier "com.spooktacular.app.cli"' unpacked/Spooktacular/spook
cmp unpacked/Spooktacular/spook "$app/Contents/Helpers/spook"
cmp unpacked/Spooktacular/install.sh Service/install.sh
cmp unpacked/Spooktacular/LICENSE LICENSE
[[ $(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist") == "$version" ]]
xcrun stapler validate "$app"
spctl -a -t exec -vv "$app"
gh api --method PATCH "repos/$repo/releases/$id" -F draft=false --jq .html_url
echo "staged=true" >> "$GITHUB_OUTPUT"
