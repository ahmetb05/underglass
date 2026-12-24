#!/usr/bin/env bash
# Builds Underglass, puts it in /Applications and starts it.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
./build.sh

pkill -x Underglass || true
for _ in {1..20}; do pgrep -xq Underglass || break; sleep 0.1; done
rm -rf /Applications/Underglass.app
cp -R build/Underglass.app /Applications/Underglass.app
open /Applications/Underglass.app
echo "Installed and started /Applications/Underglass.app"
