#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
stage="$(mktemp -d "${TMPDIR:-/tmp}/vitals.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/Vitals.app"
mkdir -p "$app/Contents/"{MacOS,Resources} "$stage/Vitals.iconset"
sdk="$(xcrun --show-sdk-version | cut -d. -f1)"
defines=()
if (( sdk >= 26 )); then defines=(-D LIQUID_GLASS); fi
xcrun clang -O2 -mmacosx-version-min=14.0 -c Sources/Sensors.c -o "$stage/Sensors.o"
xcrun swiftc -Osize -target "$(uname -m)-apple-macosx14.0" "${defines[@]}" \
  -import-objc-header Sources/Sensors.h \
  Sources/Main.swift Sources/StatusLabel.swift Sources/Metrics.swift Sources/Monitor.swift Sources/Panel.swift "$stage/Sensors.o" \
  -framework IOKit -o "$app/Contents/MacOS/Vitals"
xcrun swift Sources/MakeIcon.swift "$stage/icon.png"
for size in 16 32 128 256; do
  sips -z "$size" "$size" "$stage/icon.png" --out "$stage/Vitals.iconset/icon_${size}x${size}.png" >/dev/null
  sips -z "$((size*2))" "$((size*2))" "$stage/icon.png" --out "$stage/Vitals.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$stage/Vitals.iconset" -o "$app/Contents/Resources/Vitals.icns"
cp Info.plist "$app/Contents/Info.plist"
codesign --force --deep --sign - "$app"
codesign --verify --deep --strict "$app"
ditto "$app" Vitals.app
if [[ "${1:-}" == --install ]]; then
  mkdir -p "$HOME/Applications"
  ditto "$app" "$HOME/Applications/Vitals.app"
  codesign --verify --deep --strict "$HOME/Applications/Vitals.app"
fi
printf 'Built %s/Vitals.app\n' "$PWD"
