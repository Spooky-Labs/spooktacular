#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
bundle exec ruby .github/scripts/check-docs.rb
bash -n .github/scripts/download-verified-release.sh
ruby -c .github/scripts/check-swift-style.rb
ruby -c .github/scripts/coverage.rb
node --check website/scripts/prepare.mjs
node --check website/scripts/integrate.mjs
bundle exec ruby .github/scripts/check-recipes.rb
ruby .github/scripts/agent-index.rb --check
ruby .github/scripts/test-draft.rb
