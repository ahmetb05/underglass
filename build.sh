#!/usr/bin/env bash
# Builds build/Underglass.app.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

swift build --disable-sandbox -c release
BINARY="$(swift build --disable-sandbox -c release --show-bin-path)/Underglass"
CONTENTS="build/Underglass.app/Contents"

rm -rf build/Underglass.app
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$BINARY" "$CONTENTS/MacOS/Underglass"
cp Resources/Info.plist "$CONTENTS/Info.plist"
if [[ ! -f build/AppIcon.icns || Scripts/MakeIcon.swift -nt build/AppIcon.icns ]]; then
    swift Scripts/MakeIcon.swift build/AppIcon.icns
fi
cp build/AppIcon.icns "$CONTENTS/Resources/AppIcon.icns"

# Hardened runtime: no code can be injected into the app. The entitlements add the sandbox.
codesign --force --sign - --options runtime --entitlements Resources/Underglass.entitlements build/Underglass.app
codesign --verify --strict build/Underglass.app
echo "Built build/Underglass.app"
