#!/bin/bash
# Builds the Ubuntu app next to this script. Needs Swift, and: sudo apt install libadwaita-1-dev
set -euo pipefail
cd "$(dirname "$0")"
SHARED="../mac/Core.swift ../mac/Serial.swift ../mac/Help.swift ../mac/GraphShape.swift ../mac/Garage.swift ../mac/Store.swift"
C=(); for f in $(pkg-config --cflags libadwaita-1); do C+=(-Xcc "$f"); done
swiftc -O -parse-as-library -static-stdlib -I CGtk "${C[@]}" $SHARED Ui.swift Graph.swift Guide.swift Window.swift ${1:-Main.swift} $(pkg-config --libs libadwaita-1 | sed 's/-Wl,[^ ]*//g; s/-pthread//') -o "${2:-mini-z-settings}"
echo "Built: $PWD/${2:-mini-z-settings}"
