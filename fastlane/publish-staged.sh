#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
exec bundle exec fastlane mac publish_staged
