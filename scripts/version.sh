#!/bin/bash
# Prepares a version: closes "Unreleased" in the changelog and updates the app.
# scripts/version.sh 0.4.0
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1:-}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Use a version such as 0.4.0" >&2; exit 1; }
if grep -q "^## $version " CHANGELOG.md; then echo "$version is already in CHANGELOG.md" >&2; exit 1; fi
./scripts/notes.sh Unreleased > /dev/null

changelog="$(awk -v title="## $version · $(date +%F)" '/^## Unreleased/{print; print ""; print title; next} 1' CHANGELOG.md)"
echo "$changelog" > CHANGELOG.md
plist=Packaging/Info.plist
build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' $plist)"
# Edits only the two values, so the rest of the file keeps its order.
sed -i '' -e "/<key>CFBundleShortVersionString</{n;s|<string>.*<|<string>$version<|;}" \
  -e "/<key>CFBundleVersion</{n;s|<string>.*<|<string>$((build + 1))<|;}" $plist
echo "Almena $version (build $((build + 1)))"
