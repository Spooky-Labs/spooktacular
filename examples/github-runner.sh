#!/bin/bash
# Spooktacular 0.7+ user data for a fresh Apple Silicon macOS guest.
# Install only. Supply registration credentials separately after first boot.
set -eu
user=${SPOOK_GUEST_USER:?Missing initial guest account}
[[ $user =~ ^[a-z][a-z0-9_-]*$ ]] && [[ $(/usr/bin/id -u "$user") -gt 0 ]] || exit 64

# The staged script belongs to root. Pass the installer over stdin to the guest user.
exec /usr/bin/sudo -n -H -u "$user" -- /bin/bash -se <<'INSTALL'
set -u
[[ $EUID -ne 0 && $(uname -s) == Darwin && $(uname -m) == arm64 ]] || exit 64
umask 077
cd "$HOME"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
url='https://github.com/actions/runner/releases/download/v2.339.1/actions-runner-osx-arm64-2.339.1.tar.gz'
sha256='7858ee3f0b31047857e4d2a5ab1858ac57dc585152033cc3c806434376826962'

# Allow time for DNS and the network to come up. Fail closed on TLS and HTTP errors.
for delay in 1 2 4 0; do
  if curl -q --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
      --connect-timeout 10 --max-time 300 --output package "$url"; then
    break
  else
    code=$?
    case $code in
      5|6|7|28|52|55|56) [[ $delay -gt 0 ]] || exit "$code" ;;
      *) exit "$code" ;;
    esac
    sleep "$delay"
  fi
done
printf '%s  package\n' "$sha256" | shasum -a 256 -c -
mkdir "$HOME/actions-runner"
tar -xzf package -C "$HOME/actions-runner"
cd "$HOME/actions-runner"
test -x run.sh
./bin/Runner.Listener --version
INSTALL
