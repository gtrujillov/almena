#!/bin/bash
# Builds dist/Almena.app and, with --release, a universal app and its DMG.
#   SIGN_IDENTITY   "Developer ID Application: …". Without it, the signature is local (ad hoc).
#   NOTARY_PROFILE  notarytool profile. Notarizes and staples the app and the DMG.
set -euo pipefail
cd "$(dirname "$0")/.."
release=false; [[ "${1:-}" == "--release" ]] && release=true
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Packaging/Info.plist)"
identity="${SIGN_IDENTITY:--}"
flags=(-c release --only-use-versions-from-resolved-file)
archs=("$(uname -m)"); $release && archs=(arm64 x86_64)

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
# The program keeps the path where it was built: what people download must not name the folders of whoever builds it.
$release && flags+=(--scratch-path "$stage/build")

binaries=(); indexers=()
for arch in "${archs[@]}"; do
    target=("${flags[@]}" --triple "$arch-apple-macosx14.0")
    swift build "${target[@]}" --product Almena
    swift build "${target[@]}" --product almena-indexer
    products="$(swift build "${target[@]}" --show-bin-path)"
    binaries+=("$products/Almena"); indexers+=("$products/almena-indexer")
done
app="$stage/Almena.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources" dist
lipo -create "${binaries[@]}" -output "$app/Contents/MacOS/Almena"
lipo -create "${indexers[@]}" -output "$app/Contents/Helpers/almena-indexer"
chmod 755 "$app/Contents/MacOS/Almena" "$app/Contents/Helpers/almena-indexer"
strip -x "$app/Contents/MacOS/Almena" "$app/Contents/Helpers/almena-indexer"
install -m 644 Packaging/Info.plist "$app/Contents/Info.plist"
install -m 644 Packaging/Almena.icns LICENSE THIRD_PARTY_NOTICES.md "$app/Contents/Resources/"
cp -R Sources/Almena/Resources/. "$app/Contents/Resources/"
for language in Sources/Almena/Resources/Languages/*.json; do
    code="$(basename "$language" .json)"
    mkdir -p "$app/Contents/Resources/$code.lproj"
    # macOS shows this text when it asks for the microphone.
    plutil -create xml1 "$app/Contents/Resources/$code.lproj/InfoPlist.strings"
    plutil -insert NSMicrophoneUsageDescription -string "$(plutil -extract "$code" raw Packaging/Microphone.json)" "$app/Contents/Resources/$code.lproj/InfoPlist.strings"
done
find "$products" -maxdepth 1 -name 'SwiftTerm_*.bundle' -exec cp -R {} "$app/Contents/Resources/" \;
find "$app" -name .DS_Store -delete
xattr -cr "$app"

sign=(--force --options runtime --sign "$identity")
if [[ "$identity" == "-" ]]; then sign+=(--timestamp=none); else sign+=(--timestamp); fi
codesign "${sign[@]}" "$app/Contents/Helpers/almena-indexer"
codesign "${sign[@]}" --entitlements Packaging/Almena.entitlements "$app"
codesign --verify --strict --deep "$app"

notarize() { xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait; }
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    ditto -c -k --keepParent "$app" "$stage/app.zip"
    notarize "$stage/app.zip"
    xcrun stapler staple "$app"
fi
rm -rf dist/Almena.app
cp -R "$app" dist/Almena.app
echo "dist/Almena.app · $version · $(lipo -archs dist/Almena.app/Contents/MacOS/Almena)"

if $release; then
    dmg="dist/Almena-$version.dmg"
    mkdir "$stage/dmg"
    cp -R "$app" "$stage/dmg/"
    ln -s /Applications "$stage/dmg/Applications"
    cp LICENSE "$stage/dmg/License.txt"
    # Once it is notarized, macOS opens it without this.
    [[ -n "${NOTARY_PROFILE:-}" ]] || cp "Packaging/First time.txt" "$stage/dmg/"
    hdiutil create -quiet -ov -volname Almena -srcfolder "$stage/dmg" -format UDZO "$dmg"
    if [[ "$identity" != "-" ]]; then codesign --force --sign "$identity" --timestamp "$dmg"; fi
    if [[ -n "${NOTARY_PROFILE:-}" ]]; then notarize "$dmg"; xcrun stapler staple "$dmg"; fi
    (cd dist && shasum -a 256 "Almena-$version.dmg" > "Almena-$version.dmg.sha256")
    echo "$dmg"
fi
