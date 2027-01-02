#!/bin/bash
# Builds "Listy.app" into ./build. Needs macOS 14+ and Xcode or the Command Line Tools.
#
# Optional settings (used by the GitHub release workflow):
#   UNIVERSAL=1          build one app for both Apple silicon and Intel Macs
#   SIGN_IDENTITY="…"    sign with a Developer ID certificate instead of the ad-hoc signature
set -euo pipefail
cd "$(dirname "$0")/.."

. scripts/swift-release.sh
build_release || exit 1

APP="build/Listy.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Listy" "$APP/Contents/MacOS/Listy"
cp Support/Info.plist "$APP/Contents/Info.plist"
cp Support/Icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Support/PrivacyInfo.xcprivacy "$APP/Contents/Resources/PrivacyInfo.xcprivacy"
# The app's sounds (made by scripts/make-sounds.py), and who recorded them.
mkdir -p "$APP/Contents/Resources/Sounds"
cp Support/Sounds/*.caf Support/Sounds/CREDITS.md "$APP/Contents/Resources/Sounds/"
# The rooms you can hang your tasks in: their pictures, and their letters with the licences of those.
mkdir -p "$APP/Contents/Resources/Rooms"
cp Support/Rooms/CREDITS.md "$APP/Contents/Resources/Rooms/"
for room in Support/Rooms/*/; do
    mkdir "$APP/Contents/Resources/Rooms/$(basename "$room")"
    cp "$room"*.* "$APP/Contents/Resources/Rooms/$(basename "$room")/"
done
# The guide (made from docs/GUIDE.md by scripts/make-guide.py).
cp Support/Guide.html "$APP/Contents/Resources/Guide.html"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# The public half of the admin's signing key, so the app can check invites (it can't make them).
# Made by Listy Admin on the admin's Mac; the private half never leaves that Mac.
if [ -s Support/access-public-key.txt ]; then
    plutil -replace ListyAccessKey -string "$(tr -d ' \n\r' < Support/access-public-key.txt)" "$APP/Contents/Info.plist"
else
    echo "note: Support/access-public-key.txt is missing, so this build can't be unlocked (sample-data mode still works)." >&2
fi
# Leave out the internal names that make the program easier to take apart. (KEEP_NAMES=1, for scripts/speed.sh and the random walk only: leaves them in,
# so that what takes long has a name.)
[ -n "${KEEP_NAMES:-}" ] || strip -x "$APP/Contents/MacOS/Listy" 2>/dev/null || true

# Check the bundle before signing: Info.plist must be valid and the program must run on this Mac.
plutil -lint "$APP/Contents/Info.plist" >/dev/null
if ! lipo -info "$APP/Contents/MacOS/Listy" >/dev/null 2>&1; then
    echo "error: the built program is missing or damaged." >&2
    exit 1
fi

if [ -n "${SIGN_IDENTITY:-}" ]; then
    # Developer ID signature with the hardened runtime, ready for Apple's notarization.
    codesign --force --options runtime --timestamp \
        --entitlements Support/Release.entitlements \
        --sign "$SIGN_IDENTITY" "$APP"
else
    # Ad-hoc signature so macOS can remember Calendar permission and Keychain access. With the hardened runtime, so other
    # programs can't load their code into Listy, or read its memory, to get at your sign-ins.
    if [ -n "${KEEP_NAMES:-}" ]; then codesign --force --sign - "$APP"
    else codesign --force --options runtime --entitlements Support/Release.entitlements --sign - "$APP"; fi
fi
codesign --verify --strict "$APP"

echo ""
echo "Done: $APP"
