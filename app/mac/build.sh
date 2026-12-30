#!/bin/bash
# Builds "Mini-Z Settings.app" next to this script's parent folder, after the tests pass.
set -euo pipefail
cd "$(dirname "$0")"
SRC="Core.swift Serial.swift Help.swift GraphShape.swift Graphs.swift Garage.swift Store.swift Guide.swift App.swift"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
APP="$TMP/Mini-Z Settings.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -parse-as-library $SRC Wiring.swift Tests.swift -o "$TMP/tests" & A=$!
swiftc -O -parse-as-library -target arm64-apple-macosx14.0 $SRC Main.swift -o "$TMP/arm64" & B=$!
swiftc -O -parse-as-library -target x86_64-apple-macosx14.0 $SRC Main.swift -o "$TMP/x86_64" & C=$!
wait $A; wait $B; wait $C
lipo -create "$TMP/arm64" "$TMP/x86_64" -output "$APP/Contents/MacOS/MiniZSettings"
cp AppIcon.icns "$APP/Contents/Resources/"
"$TMP/tests" ../../backups/mr03ve_original_20261226.json ${1:+"$1"}
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Mini-Z Settings</string>
<key>CFBundleIdentifier</key><string>io.github.erayaydogdu.miniz-settings</string>
<key>CFBundleExecutable</key><string>MiniZSettings</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0.1</string>
<key>CFBundleVersion</key><string>1.0.1</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>NSHumanReadableCopyright</key><string>MIT License. Not made or approved by Kyosho.</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force -s - "$APP"
ditto "$APP" "../Mini-Z Settings.app"
echo "Built: $(cd .. && pwd)/Mini-Z Settings.app"
