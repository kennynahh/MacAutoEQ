#!/bin/bash
# Builds a release of MenuBarEQ and packages it as a zip for GitHub Releases.
#
#   ./scripts/release.sh 1.0.0
#
# Output: release/MenuBarEQ-<version>.zip  (upload this to the GitHub release)
#
# Signing, chosen automatically:
#   - No settings: ad-hoc signed. Works, but people downloading it must approve
#     it once in System Settings > Privacy & Security ("Open Anyway").
#   - With an Apple Developer account, set these first and the app is signed
#     with your Developer ID and notarized, so it opens with no warning:
#       export DEVELOPER_ID="Developer ID Application: Your Name (TEAMID)"
#       export NOTARY_PROFILE="MenuBarEQ-notary"   # see RELEASING.md, step A2
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-}"
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]]; then
    echo "Usage: $0 <version>   e.g. $0 1.0.0" >&2
    exit 1
fi
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"

APP_NAME="MenuBarEQ"
OUT="release"
APP="$OUT/$APP_NAME.app"
ZIP="$OUT/$APP_NAME-$VERSION.zip"

echo "==> Building $APP_NAME $VERSION ($BUILD_NUMBER) for Apple silicon and Intel"
swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/$APP_NAME"

echo "==> Assembling $APP"
rm -rf "$OUT"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
cp Support/Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP/Contents/Info.plist"

if [[ -n "${DEVELOPER_ID:-}" ]]; then
    echo "==> Signing with $DEVELOPER_ID"
    codesign --force --timestamp --options runtime \
        --entitlements Support/MenuBarEQ.entitlements \
        --sign "$DEVELOPER_ID" "$APP"
else
    echo "==> No DEVELOPER_ID set: ad-hoc signing (users will see a one-time warning)"
    codesign --force --sign - --entitlements Support/MenuBarEQ.entitlements "$APP"
fi
codesign --verify --deep --strict "$APP"

# ditto (not Finder's or `zip`'s compression) keeps the signature intact.
ditto -c -k --keepParent "$APP" "$ZIP"

if [[ -n "${DEVELOPER_ID:-}" && -n "${NOTARY_PROFILE:-}" ]]; then
    echo "==> Notarizing (usually takes 1-5 minutes)"
    xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$APP"
    rm "$ZIP"
    ditto -c -k --keepParent "$APP" "$ZIP"   # re-zip with the notarization ticket attached
    spctl --assess --type execute --verbose "$APP"
elif [[ -n "${DEVELOPER_ID:-}" ]]; then
    echo "!! DEVELOPER_ID is set but NOTARY_PROFILE is not: signed but NOT notarized." >&2
fi

shasum -a 256 "$ZIP" | tee "$ZIP.sha256"
echo
echo "Done: $ZIP"
echo "Upload it to a new GitHub release (see RELEASING.md)."
