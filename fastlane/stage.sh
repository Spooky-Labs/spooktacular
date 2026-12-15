#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
case ${1:-} in
    --check) exec bundle exec fastlane mac verify ;;
    "") exec bundle exec fastlane mac stage ;;
    *) exit 2 ;;
esac
