#!/bin/bash
# Builds the demo app, puts it in ~/Applications and opens it. Extra words are passed on, for example:
#   scripts/run-demo.sh --fresh --skip-welcome
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build-app.sh demo | tail -1
APP="$HOME/Applications/CopyAttic Demo.app"
pkill -f "CopyAttic Demo.app/Contents/MacOS" && sleep 1 || true
mkdir -p "$HOME/Applications"
rm -rf "$APP"
ditto "build/CopyAttic Demo.app" "$APP"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP"
open "$APP" --args "$@"
