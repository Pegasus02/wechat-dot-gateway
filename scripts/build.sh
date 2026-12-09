#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/build/微信 Dot 网关.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp mac/Info.plist "$app/Contents/Info.plist"
cp assets/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
xcrun clang -fobjc-arc -Wall -Wextra -Wno-unused-parameter -Wno-incompatible-pointer-types -framework AppKit mac/Panel.m -o "$app/Contents/MacOS/ZichaoGatewayPanel"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
printf '%s\n' "$app"
