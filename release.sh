#!/bin/bash
# Makes a notarized disk image for public download: build/WinHabit-<version>.dmg
#
# One-time setup (needs a paid Apple Developer Program membership):
#   1. Create a "Developer ID Application" certificate in Xcode
#      (Settings > Accounts > Manage Certificates > +).
#   2. Save notarization credentials in your keychain under the name "winhabit":
#        xcrun notarytool store-credentials winhabit --apple-id YOUR_APPLE_ID --team-id YOUR_TEAM_ID
#      (it asks for an app-specific password from account.apple.com)
set -euo pipefail
cd "$(dirname "$0")"
source ./config.sh
PROFILE="${NOTARY_PROFILE:-winhabit}"

[ -n "$DONATE_URL" ] || { echo "Set DONATE_URL in config.sh first."; exit 1; }
[ "$BUNDLE_ID" != "local.tabsnap" ] || { echo "Set your own BUNDLE_ID in config.sh first."; exit 1; }
IDENTITY="$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ {print $2; exit}')"
[ -n "$IDENTITY" ] || { echo "No Developer ID Application certificate found (see the notes at the top of this file)."; exit 1; }

SIGN_IDENTITY="$IDENTITY" ./build.sh
APP="build/$APP_NAME.app"
# Release builds get a secure timestamp, which notarization requires.
codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP"

DMG="build/$APP_NAME-$VERSION.dmg"
STAGE="$(mktemp -d)"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE"
codesign --force --timestamp --sign "$IDENTITY" "$DMG"

xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature -v "$DMG"
echo "Ready to publish: $DMG"
