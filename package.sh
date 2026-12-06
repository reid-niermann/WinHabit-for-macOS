#!/bin/bash
# Makes build/WinHabit-<version>.dmg for sharing WITHOUT an Apple Developer ID.
# The app is not notarized, so people must approve it once in
# System Settings > Privacy & Security > Open Anyway (see README).
# With a Developer ID certificate, use release.sh instead.
set -euo pipefail
cd "$(dirname "$0")"
source ./config.sh

SIGN_IDENTITY="-" ./build.sh
APP="build/$APP_NAME.app"
codesign --verify --strict "$APP"

DMG="build/$APP_NAME-$VERSION.dmg"
STAGE="$(mktemp -d)"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname "$DISPLAY_NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"
echo "Made $DMG"
