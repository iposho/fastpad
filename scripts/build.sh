#!/bin/zsh
# Собирает build/FastPad.app
set -euo pipefail
cd "${0:A:h}/.."
source scripts/sdk.sh

APP=build/FastPad.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp Resources/Info.plist "$APP/Contents/"
cp docs/help.*.md "$APP/Contents/Resources/"
swiftc $FLAGS -O Sources/FastPad/**/*.swift -o "$APP/Contents/MacOS/FastPad"
codesign --force --sign - "$APP"
echo "Готово: $APP"
