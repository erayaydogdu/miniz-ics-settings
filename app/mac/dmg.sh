#!/bin/bash
# Packs the app made by build.sh into dist/Mini-Z-Settings-<version>.dmg
set -euo pipefail
cd "$(dirname "$0")/.."
APP="Mini-Z Settings.app"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$APP/Contents/Info.plist")
codesign --verify --strict "$APP"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
ditto "$APP" "$TMP/dmg/$APP"
cp ../LICENSE "$TMP/dmg/License.txt"
ln -s /Applications "$TMP/dmg/Applications"
cat > "$TMP/dmg/Read me first.txt" <<'T'
Mini-Z Settings

1. Drag "Mini-Z Settings" onto the Applications folder.
2. Open it from Applications. macOS blocks it the first time,
   because this free app is not registered with Apple.
3. Open System Settings > Privacy & Security, scroll down
   and press "Open Anyway".

First steps: Help > Mini-Z Settings Help
Project page: https://github.com/erayaydogdu/miniz-ics-settings

Not made or approved by Kyosho. Use at your own risk.
T
mkdir -p ../dist
OUT="../dist/Mini-Z-Settings-$VERSION.dmg"
hdiutil create -quiet -ov -fs HFS+ -format UDZO -volname "Mini-Z Settings" -srcfolder "$TMP/dmg" "$OUT"
hdiutil verify -quiet "$OUT"
(cd ../dist && shasum -a 256 "$(basename "$OUT")")
