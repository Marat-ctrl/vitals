#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="${1:-Vitals.app}"
test -x "$app/Contents/MacOS/Vitals" || { echo "Missing Vitals executable"; exit 1; }
/usr/libexec/PlistBuddy -c 'Print :LSUIElement' "$app/Contents/Info.plist" | grep -qx true
codesign --verify --deep --strict "$app"
"$app/Contents/MacOS/Vitals" --check
