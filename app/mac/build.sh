#!/bin/bash
# Builds "Mini-Z Settings.app" next to this script's parent folder, after the tests pass.
set -euo pipefail
cd "$(dirname "$0")"
SRC="Core.swift Serial.swift Help.swift Graphs.swift Garage.swift App.swift"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
APP="$TMP/Mini-Z Settings.app"
mkdir -p "$APP/Contents/MacOS"
swiftc -parse-as-library $SRC Tests.swift -o "$TMP/tests" & A=$!
swiftc -O -parse-as-library -target "$(uname -m)-apple-macosx14.0" $SRC Main.swift -o "$APP/Contents/MacOS/MiniZSettings" & B=$!
wait $A; wait $B
"$TMP/tests" ../../backups/mr03ve_original_20261226.json ${1:+"$1"}
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Mini-Z Settings</string>
<key>CFBundleIdentifier</key><string>local.miniz.settings</string>
<key>CFBundleExecutable</key><string>MiniZSettings</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.9.2</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force -s - "$APP"
ditto "$APP" "../Mini-Z Settings.app"
echo "Built: $(cd .. && pwd)/Mini-Z Settings.app"
