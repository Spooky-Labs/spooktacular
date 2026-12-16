#!/bin/bash
# sudo Service/install.sh /path/to/signed/products operator [service-account]
# First installation only. Never unload a daemon that may have running guests.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
fail() { echo "spook: $*" >&2; exit 1; }
[[ $EUID == 0 && $# -ge 2 && $# -le 3 ]] || fail "Usage: sudo $0 PRODUCTS OPERATOR [SERVICE_ACCOUNT]"
products=$(cd "$1" && pwd -P)
owner=$(id -u "$2")
account=$(id -un "${3:-$2}")
[[ $owner != 0 && $(id -u "$account") != 0 ]] || fail "Both accounts must be unprivileged."
label=com.spooktacular.app.daemon
job="/Library/LaunchDaemons/$label.plist"
storage="/Library/Application Support/Spooktacular"
app="/Applications/Spooktacular.app"
cli=/usr/local/bin/spook
manual=/usr/local/share/man/man1/spook.1

[[ -f "$products/spook.1" && ! -L "$products/spook.1" ]] || fail "Missing spook.1 in the distribution."
for entry in "$job" "$app" "$cli" "$manual" "$storage"; do
    [[ ! -e $entry && ! -L $entry ]] || fail "$entry already exists. Refusing to replace a live installation."
done

verify() {
    codesign --verify --strict --deep -R="anchor apple generic and certificate leaf[subject.OU] = \"4AM5US9G8B\" and identifier \"$2\"" "$1"
}
verify "$products/Spooktacular.app" com.spooktacular.app
verify "$products/spook" com.spooktacular.app.cli
stage=$(mktemp -d /private/tmp/spook-install.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
ditto "$products/Spooktacular.app" "$stage/Spooktacular.app"
install -m 755 "$products/spook" "$stage/spook"
install -m 644 "$products/spook.1" "$stage/spook.1"
chown -Rh root:wheel "$stage"
chmod -R go-w "$stage"
verify "$stage/Spooktacular.app" com.spooktacular.app
verify "$stage/spook" com.spooktacular.app.cli

codesign -d --entitlements - --xml "$stage/Spooktacular.app" > "$stage/entitlements.plist"
for key in com.apple.security.virtualization com.apple.developer.networking.vmnet; do
    value=$(/usr/libexec/PlistBuddy -c "Print :$key" "$stage/entitlements.plist")
    [[ $value == true ]] || fail "Missing entitlement $key"
done

cat > "$stage/job.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key><array>
    <string>$app/Contents/MacOS/spookd</string>
    <string>--owner</string><string>$owner</string>
  </array>
  <key>UserName</key><string>$account</string>
  <key>MachServices</key><dict><key>$label</key><true/></dict>
  <key>ProcessType</key><string>Standard</string>
</dict></plist>
PLIST
plutil -lint "$stage/job.plist"
mkdir -p /usr/local/bin /usr/local/share/man/man1
mkdir -m 700 "$storage"
chown "$account" "$storage"
mv "$stage/Spooktacular.app" "$app"
install -m 755 "$stage/spook" "$cli"
install -o root -g wheel -m 644 "$stage/spook.1" "$manual"
install -o root -g wheel -m 644 "$stage/job.plist" "$job"
launchctl bootstrap system "$job"
echo "Installed Spooktacular for $2. Run spook info as $2."
