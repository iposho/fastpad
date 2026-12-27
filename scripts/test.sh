#!/bin/zsh
# Сценарии перезапуска и потери данных. Каждый шаг это отдельный процесс; сессия во временной папке.
set -euo pipefail
cd "${0:A:h}/.."
source scripts/sdk.sh

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir "$TMP/src" "$TMP/work"
cp -R Sources/FastPad/. "$TMP/src/"
sed -i '' 's/^@main$//' "$TMP/src/FastPadApp.swift"
cp Tests/main.swift "$TMP/main.swift"
swiftc $FLAGS -O "$TMP"/src/**/*.swift "$TMP/main.swift" -o "$TMP/tests"

export FASTPAD_SESSION_DIR="$TMP/work/s"
run() { "$TMP/tests" "$1" "$TMP/work" | tee -a "$TMP/log" }
for step in typeAndDie afterDie restore corrupt; do run $step; done
echo '{garbage' > "$FASTPAD_SESSION_DIR/manifest.json"
rm -f "$FASTPAD_SESSION_DIR/manifest.backup.json"
for step in afterCorrupt afterClose final closed reopened text logs yamlLine editor features legacy migrate preferences dotfiles dotfilesRestored; do run $step; done
if grep -q FAIL "$TMP/log"; then echo "ЕСТЬ ПАДЕНИЯ"; exit 1; fi
echo "Все проверки прошли"
