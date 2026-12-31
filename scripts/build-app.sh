#!/bin/bash
# Builds CopyAttic.app into build/.
#   scripts/build-app.sh         the real app, for Apple silicon and Intel
#   scripts/build-app.sh demo    the demo app for tests and recordings, this Mac's processor only
set -euo pipefail
cd "$(dirname "$0")/.."

NAME=CopyAttic
ID=io.github.arjinjoshi.CopyAttic
FLAGS=(-c release)
if [[ "${1:-}" == demo ]]; then
    NAME="CopyAttic Demo"
    ID=$ID.demo
    FLAGS+=(-Xswiftc -DDEMO --scratch-path .build/demo)
else
    FLAGS+=(--arch arm64 --arch x86_64 --scratch-path .build/app)
fi

swift build "${FLAGS[@]}" --product CopyAttic
BINARY="$(swift build "${FLAGS[@]}" --show-bin-path)/CopyAttic"
APP="build/$NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY" "$APP/Contents/MacOS/CopyAttic"
strip -rSTx "$APP/Contents/MacOS/CopyAttic" 2>/dev/null
cp Resources/Info.plist "$APP/Contents/Info.plist"
mkdir -p .build/icon
xcrun actool design/AppIcon.icon --compile .build/icon --app-icon AppIcon --platform macosx --minimum-deployment-target 14.0 \
    --output-partial-info-plist .build/icon/partial.plist >/dev/null
cp .build/icon/Assets.car .build/icon/AppIcon.icns "$APP/Contents/Resources/"
[[ -f LICENSE ]] && cp LICENSE "$APP/Contents/Resources/"
plutil -replace CFBundleIdentifier -string "$ID" "$APP/Contents/Info.plist"
plutil -replace CFBundleName -string "$NAME" "$APP/Contents/Info.plist"
plutil -replace CFBundleDisplayName -string "$NAME" "$APP/Contents/Info.plist"
if [[ "${1:-}" == demo ]]; then
    # Tools that drive the demo for tests and recordings only find apps that aren't marked menu bar only.
    plutil -replace LSUIElement -bool false "$APP/Contents/Info.plist"
fi
codesign --force --options runtime --entitlements Resources/CopyAttic.entitlements --sign - "$APP" 2>/dev/null
codesign --verify --strict "$APP"
echo "$APP  $(du -sh "$APP" | cut -f1)  $(lipo -archs "$APP/Contents/MacOS/CopyAttic")"
