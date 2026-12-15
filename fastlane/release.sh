#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$PWD
mode=$1
work=$(mktemp -d "$TMPDIR/spook-build.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/src"
cp -R Daemon MyTool Service Shared spooktacular.xcodeproj "$work/src/"
cd "$work/src"
version=$(sed -n 's/^let spookVersion = "\(.*\)"/\1/p' Shared/Protocol.swift)
if [[ $mode == release && -n ${GITHUB_ACTIONS:-} ]]; then
    if [[ $GITHUB_EVENT_NAME == workflow_dispatch ]]; then GITHUB_REF_NAME="v$version"; fi
    [[ $GITHUB_REF_NAME =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || exit 2
    version=$(echo "$GITHUB_REF_NAME" | cut -c2-)
    sed -i '' "s/^let spookVersion = .*/let spookVersion = \"$version\"/" Shared/Protocol.swift
fi

project=spooktacular.xcodeproj
archive="$work/Spooktacular.xcarchive"
app="$archive/Products/Applications/Spooktacular.app"
xcodebuild -project "$project" -target MyTool -configuration Release \
    CODE_SIGNING_ALLOWED=NO SYMROOT="$work/out" OBJROOT="$work/obj" build
xcodebuild -project "$project" -scheme Spooktacular -destination generic/platform=macOS \
    -configuration Release -archivePath "$archive" CODE_SIGNING_ALLOWED=NO \
    MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="${GITHUB_RUN_NUMBER:-1}" archive

# Preserve the CLI signing identifier when Xcode re-signs the nested tool.
mkdir -p "$app/Contents/Helpers"
cli="$app/Contents/Helpers/spook"
cp "$work/out/Release/spook" "$cli"
codesign -f -s - --options runtime --identifier com.spooktacular.app.cli "$cli"
codesign -f -s - --options runtime --entitlements Service/Spook.entitlements "$app"
"$cli" --version | grep -F "spook $version "
"$cli" --help | grep -F 'spook create'
if [[ $mode == build ]]; then exit 0; fi
[[ $mode == release ]] || exit 2

umask 077
if [[ -z ${GITHUB_ACTIONS:-} ]]; then
    # Use the signed-in Xcode account locally. Never publish from the Mac.
    cp "$root/fastlane/ExportOptions.plist" "$work/upload.plist"
    plutil -replace destination -string upload "$work/upload.plist"
    xcodebuild -exportArchive -archivePath "$archive" -exportPath "$work/upload" \
        -exportOptionsPlist "$work/upload.plist" -allowProvisioningUpdates
    for attempt in {1..60}; do
        if xcodebuild -exportNotarizedApp -archivePath "$archive" -exportPath "$work/export" \
            -allowProvisioningUpdates >"$work/ticket.log" 2>&1; then
            break
        fi
        if [[ $attempt == 60 ]]; then cat "$work/ticket.log"; exit 1; fi
        sleep 20
    done
else
    key="$work/AuthKey_$APPLE_API_KEY_ID.p8"
    if [[ $APPLE_API_KEY_P8 == *"BEGIN PRIVATE KEY"* ]]; then
        printf '%b\n' "$APPLE_API_KEY_P8" > "$key"
    else
        printf '%s' "$APPLE_API_KEY_P8" | base64 -D > "$key"
    fi
    unset APPLE_API_KEY_P8
    xcodebuild -exportArchive -archivePath "$archive" -exportPath "$work/export" \
        -exportOptionsPlist "$root/fastlane/ExportOptions.plist" -allowProvisioningUpdates \
        -authenticationKeyPath "$key" -authenticationKeyID "$APPLE_API_KEY_ID" \
        -authenticationKeyIssuerID "$APPLE_API_ISSUER_ID"
fi
cd "$work"
app=export/Spooktacular.app
cli="$app/Contents/Helpers/spook"
verify() {
    codesign --verify --strict --deep -R="anchor apple generic and certificate leaf[subject.OU] = \"4AM5US9G8B\" and identifier \"$2\"" "$1"
    codesign -dv --verbose=2 "$1" 2>&1 | grep '^Authority=Developer ID Application:'
}
verify "$app" com.spooktacular.app
verify "$cli" com.spooktacular.app.cli
codesign -d --entitlements - --xml "$app" > entitlements.plist
for entitlement in com.apple.security.virtualization com.apple.developer.networking.vmnet; do
    [[ $(/usr/libexec/PlistBuddy -c "Print :$entitlement" entitlements.plist) == true ]]
done
if [[ -n ${GITHUB_ACTIONS:-} ]]; then
    ditto -c -k --keepParent "$app" submission.zip
    xcrun notarytool submit submission.zip --key "$key" --key-id "$APPLE_API_KEY_ID" \
        --issuer "$APPLE_API_ISSUER_ID" --wait --timeout 30m --output-format json > result.json
    [[ $(plutil -extract status raw result.json) == Accepted ]] || { cat result.json; exit 1; }
    xcrun stapler staple "$app"
fi
xcrun stapler validate "$app"
spctl --assess --type execute --verbose "$app"
umask 022
mkdir Spooktacular
ditto "$app" Spooktacular/Spooktacular.app
cp "$cli" Spooktacular/spook
cp "$root/Service/install.sh" Spooktacular/install.sh
cp "$root/LICENSE" Spooktacular/LICENSE
mkdir -p "$root/build/release"
zipname="Spooktacular-$version-macos-arm64.zip"
ditto -c -k --sequesterRsrc --keepParent Spooktacular "$root/build/release/$zipname"
cd "$root/build/release"
shasum -a 256 "$zipname" > "$zipname.sha256"
