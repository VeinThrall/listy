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
# GitHub's Macs sometimes answer "Resource busy" for a moment (Spotlight or a virus scan still has the files open).
# Try again a few times before giving up, so a hiccup on GitHub's side doesn't fail the whole release.
made=0
for attempt in 1 2 3 4 5; do
  if hdiutil create -volname "Listy" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null; then made=1; break; fi
  echo "hdiutil was busy (try $attempt of 5); waiting and trying again..." >&2
  sleep $((attempt * 5))
done
[ "$made" = 1 ] || { echo "Could not make the disk image after 5 tries" >&2; exit 1; }

if [ -n "${SIGN_IDENTITY:-}" ]; then
    codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"
fi
echo "Done: $DMG"
