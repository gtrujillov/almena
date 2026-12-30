#!/bin/bash
# Prints the changelog of one version: scripts/notes.sh 0.4.0
set -euo pipefail
cd "$(dirname "$0")/.."
notes="$(awk -v version="$1" '/^## /{found = ($2 == version); next} found' CHANGELOG.md | sed -e '/./,$!d')"
[ -n "$notes" ] || { echo "CHANGELOG.md has no notes for $1" >&2; exit 1; }
echo "$notes"
