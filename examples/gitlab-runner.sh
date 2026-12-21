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
url='https://gitlab-runner-downloads.s3.amazonaws.com/v19.7.0/binaries/gitlab-runner-darwin-arm64'
sha256='805456f26b95b4ea936ded84688e56abafe882ab25acdaedf7ca7d8b3042c521'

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
mkdir -p "$HOME/bin"
[[ ! -e "$HOME/bin/gitlab-runner" && ! -L "$HOME/bin/gitlab-runner" ]] || exit 73
install -m 755 package "$HOME/bin/gitlab-runner"
"$HOME/bin/gitlab-runner" --version
INSTALL
