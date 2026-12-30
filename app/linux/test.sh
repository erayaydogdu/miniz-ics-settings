#!/bin/bash
# Runs the Mac app's own checks on Ubuntu, then clicks through the real window with a simulated car.
# Give a folder to keep the pictures. The window opens in a private, invisible desktop, so nothing shows on the screen.
set -euo pipefail
cd "$(dirname "$0")"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
OUT=${1:-$TMP}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
cat > "$TMP/Pty.swift" <<'S'
import Foundation
// Glibc hides these from Swift. Only the simulated car needs them.
@_silgen_name("posix_openpt") func posix_openpt(_ flags: Int32) -> Int32
@_silgen_name("grantpt") @discardableResult func grantpt(_ fd: Int32) -> Int32
@_silgen_name("unlockpt") @discardableResult func unlockpt(_ fd: Int32) -> Int32
@_silgen_name("ptsname") func ptsname(_ fd: Int32) -> UnsafeMutablePointer<CChar>
S
# The same checks as the Mac app, without the parts that need Apple's windows
T=../mac/Tests.swift
{ echo "import Foundation"; sed -n '/^func check/,/^@main/p' $T | sed '$d'; } > "$TMP/Car.swift"
{ echo "import Foundation"; sed -n '/^@main/,$p' $T | sed '/Messages must not stretch the window/,$d'; echo '        print(failures == 0 ? "ALL PASS" : "\(failures) FAILED"); exit(failures == 0 ? 0 : 1)'; echo "    }"; echo "}"; } > "$TMP/Checks.swift"
C=(); for f in $(pkg-config --cflags libadwaita-1); do C+=(-Xcc "$f"); done
swiftc -parse-as-library -I CGtk "${C[@]}" ../mac/{Core,Serial,Help,GraphShape,Garage,Store}.swift Ui.swift "$TMP"/{Pty,Car,Checks}.swift $(pkg-config --libs libadwaita-1) -o "$TMP/checks" & A=$!
./build.sh "UiTest.swift $TMP/Pty.swift $TMP/Car.swift" "$(realpath --relative-to=. "$TMP")/ui" & B=$!
wait $A; wait $B
cat > "$TMP/desktop.sh" <<'S'
# desktop.sh <folder> <colours> <command...>
P=$1; mkdir -p "$P/run" "$P/home"; chmod 700 "$P/run"; COLOURS=$2; shift 2
export XDG_RUNTIME_DIR=$P/run HOME=$P/home XDG_CONFIG_HOME=$P/home/.config XDG_CACHE_HOME=$P/home/.cache XDG_DATA_HOME=$P/home/.local/share XDG_CURRENT_DESKTOP=ubuntu:GNOME
unset DISPLAY WAYLAND_DISPLAY
gnome-shell --headless --no-x11 --wayland-display=mz-test --virtual-monitor 1400x900 > "$P/shell.log" 2>&1 & S=$!
for i in $(seq 60); do [ -S "$P/run/mz-test" ] && break; sleep 0.25; done; sleep 2
R=0; WAYLAND_DISPLAY=mz-test GDK_DEBUG=no-portals ADW_DEBUG_COLOR_SCHEME=$COLOURS timeout 90 "$@" || R=$?
kill $S; wait $S 2>/dev/null; exit $R
S
desktop() {   # helper programs of the private desktop may outlive it, so use a file and not a pipe
  local R=0; dbus-run-session -- bash "$TMP/desktop.sh" "$@" > "$1.log" 2>&1 < /dev/null || R=$?
  grep -aE "^(PASS|FAIL|ALL PASS|[0-9]+ FAILED)|mini-z|CRITICAL|Fatal|dumped" "$1.log" || true; return $R
}
mkdir -p "$OUT/dark" "$OUT/light"
"$TMP/checks" ../../backups/mr03ve_original_20261226.json & A=$!
desktop "$TMP/a" prefer-dark "$TMP/ui" ../../backups "$OUT/dark" & B=$!
desktop "$TMP/b" default "$TMP/ui" ../../backups "$OUT/light" & D=$!
R=0; for p in $A $B $D; do wait $p || R=1; done; exit $R
