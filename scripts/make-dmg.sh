#!/bin/bash
# Builds the real app and packs it into dist/CopyAttic-<version>.dmg, with a checksum beside it.
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build-app.sh
VERSION=$(plutil -extract CFBundleShortVersionString raw build/CopyAttic.app/Contents/Info.plist)
DMG="CopyAttic-$VERSION.dmg"
WORK=$(mktemp -d)
mkdir -p dist .build/tools
trap 'hdiutil detach "$WORK/volume" -quiet 2>/dev/null || true; rm -rf "$WORK"' EXIT
[[ .build/tools/dmg-layout -nt scripts/dmg-layout.swift ]] || swiftc -O scripts/dmg-layout.swift -o .build/tools/dmg-layout

mkdir -p "$WORK/volume" "$WORK/files/.background"
.build/tools/dmg-layout picture "$WORK/files/.background/background.tiff"
ditto build/CopyAttic.app "$WORK/files/CopyAttic.app"
ln -s /Applications "$WORK/files/Applications"
hdiutil create -quiet -fs HFS+ -volname CopyAttic -srcfolder "$WORK/files" -size 24m -format UDRW "$WORK/draft.dmg"
hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$WORK/volume" "$WORK/draft.dmg"
.build/tools/dmg-layout layout "$WORK/volume"
rm -rf "$WORK/volume/.fseventsd" "$WORK/volume/.Trashes"
sync
hdiutil detach -quiet "$WORK/volume"
rm -f "dist/$DMG"
hdiutil convert -quiet "$WORK/draft.dmg" -format UDZO -imagekey zlib-level=9 -o "dist/$DMG"
hdiutil verify -quiet "dist/$DMG"
(cd dist && shasum -a 256 "$DMG" > "$DMG.sha256")
ls -lh "dist/$DMG" | awk '{print $9, $5}'
cat "dist/$DMG.sha256"
