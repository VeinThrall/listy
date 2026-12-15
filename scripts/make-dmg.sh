#!/bin/bash
# Packs build/Listy.app into build/Listy.dmg: open it and drag the app onto Applications.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Listy.app"
DMG="build/Listy.dmg"
[ -d "$APP" ] || { echo "Build the app first: ./scripts/build-app.sh"; exit 1; }

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cp "scripts/dmg-readme.txt" "$STAGE/Read me first.txt"

rm -f "$DMG"
hdiutil create -volname "Listy" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null

if [ -n "${SIGN_IDENTITY:-}" ]; then
    codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"
fi
echo "Done: $DMG"
