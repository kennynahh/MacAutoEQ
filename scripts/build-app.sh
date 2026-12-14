#!/bin/bash
# Builds MenuBarEQ.app (menu bar only, ad-hoc signed) into ./build.
# A real .app makes macOS ask for "System Audio Recording" in MenuBarEQ's own
# name instead of Terminal's or Xcode's.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
BIN="$(swift build -c release --show-bin-path)/MenuBarEQ"
APP="build/MenuBarEQ.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/MenuBarEQ"
cp Support/Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP"

echo "Built $APP"
echo "Run it with: open $APP"
