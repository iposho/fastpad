#!/bin/zsh
# Собирает build/FastPad.app.
# UNIVERSAL=1 собирает universal binary (arm64 + x86_64).
# SIGN_IDENTITY="..." задаёт сертификат подписи (по умолчанию "-" — ad-hoc).
set -euo pipefail
cd "${0:A:h}/.."
source scripts/sdk.sh

APP=build/FastPad.app
MIN_OS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' Resources/Info.plist)"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
UNIVERSAL="${UNIVERSAL:-0}"
SRCS=(Sources/FastPad/**/*.swift)

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp Resources/Info.plist "$APP/Contents/"
# Пустые lproj: по ним macOS переводит стандартные пункты меню и диалогов.
for lang in en ru; do mkdir -p "$APP/Contents/Resources/$lang.lproj"; touch "$APP/Contents/Resources/$lang.lproj/InfoPlist.strings"; done
cp docs/help.*.md "$APP/Contents/Resources/"

if [[ "$UNIVERSAL" == "1" ]]; then
  TMP_ARCH=$(mktemp -d)
  trap 'rm -rf "$TMP_ARCH"' EXIT
  for arch in arm64 x86_64; do
    swiftc -swift-version 5 -target "${arch}-apple-macosx${MIN_OS}" -sdk "$SDK" -O "${SRCS[@]}" -o "$TMP_ARCH/FastPad-${arch}"
  done
  lipo -create "$TMP_ARCH/FastPad-arm64" "$TMP_ARCH/FastPad-x86_64" -output "$APP/Contents/MacOS/FastPad"
else
  swiftc -swift-version 5 -target "$(uname -m)-apple-macosx${MIN_OS}" -sdk "$SDK" -O "${SRCS[@]}" -o "$APP/Contents/MacOS/FastPad"
fi

if [[ "$SIGN_IDENTITY" == "-" ]]; then
  codesign --force --sign - "$APP"
else
  codesign --force --timestamp --options runtime --sign "$SIGN_IDENTITY" "$APP"
fi
echo "Готово: $APP"
