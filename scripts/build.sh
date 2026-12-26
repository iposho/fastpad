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
# Пустые lproj: по ним macOS переводит стандартные пункты меню и диалогов.
for lang in en ru; do mkdir -p "$APP/Contents/Resources/$lang.lproj"; touch "$APP/Contents/Resources/$lang.lproj/InfoPlist.strings"; done
cp docs/help.*.md "$APP/Contents/Resources/"
swiftc $FLAGS -O Sources/FastPad/**/*.swift -o "$APP/Contents/MacOS/FastPad"
codesign --force --sign - "$APP"
echo "Готово: $APP"
