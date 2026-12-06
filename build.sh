#!/bin/bash
# Builds build/WinHabit.app (universal: Apple silicon + Intel).
# Signing: uses $SIGN_IDENTITY if set, else a "Developer ID Application" certificate,
# else an "Apple Development" one, else ad-hoc.
set -euo pipefail
cd "$(dirname "$0")"
source ./config.sh

APP="build/$APP_NAME.app"
rm -rf "$APP" build/obj
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/obj

for arch in arm64 x86_64; do
    swiftc -O -swift-version 5 -target "$arch-apple-macos14.0" \
        Sources/*.swift -o "build/obj/$APP_NAME-$arch"
done
lipo -create build/obj/"$APP_NAME"-* -output "$APP/Contents/MacOS/$APP_NAME"
rm -rf build/obj

cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Values from config.sh are escaped so characters like & or < cannot break the file.
esc() { printf '%s' "$1" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>$(esc "$DISPLAY_NAME")</string>
    <key>CFBundleDisplayName</key><string>$(esc "$DISPLAY_NAME")</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleExecutable</key><string>$APP_NAME</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD</string>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>$(esc "$COPYRIGHT")</string>
    <key>WHUpdateRepo</key><string>$(esc "$GITHUB_REPO")</string>
    <key>WHDonationURL</key><string>$(esc "$DONATE_URL")</string>
</dict>
</plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null

# A real signing identity keeps the Accessibility / Screen Recording grants across rebuilds;
# ad-hoc signing ("-") makes macOS treat every build as a new app.
pick() { security find-identity -v -p codesigning | awk -F'"' -v k="$1" '$2 ~ k {print $2; exit}'; }
IDENTITY="${SIGN_IDENTITY:-$(pick "Developer ID Application")}"
IDENTITY="${IDENTITY:-$(pick "Apple Development")}"
# Hardened runtime is required for notarization and harmless otherwise.
codesign --force --options runtime --timestamp=none --sign "${IDENTITY:--}" "$APP"
echo "Built $APP ($VERSION, signed: ${IDENTITY:-ad-hoc})"
