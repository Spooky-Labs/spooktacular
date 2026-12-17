#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
ruby .github/scripts/check-docs.rb
node --check docs/design/components.js
node --check docs/playground.js
python3 -c 'from pathlib import Path; import xml.etree.ElementTree as ET; [ET.parse(p) for p in Path("docs").rglob("*.svg")]'
python3 .github/scripts/check-recipes.py
ruby .github/scripts/agent-index.rb --check
