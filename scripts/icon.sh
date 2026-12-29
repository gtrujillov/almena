#!/bin/bash
# Draws the icon from the same shapes the app uses.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
swiftc -parse-as-library Packaging/GenerateIcon.swift Sources/Almena/Design/Mark.swift -o "$work/icon"
"$work/icon" "$work/Almena.iconset"
iconutil -c icns "$work/Almena.iconset" -o Packaging/Almena.icns
mkdir -p docs/assets
cp "$work/Almena.iconset/icon_256x256@2x.png" docs/assets/icon.png
