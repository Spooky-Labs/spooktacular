#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
case ${1:-} in
    build|release) exec bundle exec fastlane mac "$1" ;;
    *) exit 2 ;;
esac
