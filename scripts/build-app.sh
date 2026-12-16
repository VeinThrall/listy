#!/bin/bash
# Builds "Listy.app" into ./build. Needs macOS 14+ and Xcode or the Command Line Tools.
#
# Optional settings (used by the GitHub release workflow):
#   UNIVERSAL=1          build one app for both Apple silicon and Intel Macs
#   SIGN_IDENTITY="…"    sign with a Developer ID certificate instead of the ad-hoc signature
set -euo pipefail
cd "$(dirname "$0")/.."

ARCH_FLAGS=()
if [ "${UNIVERSAL:-0}" = "1" ]; then
    ARCH_FLAGS=(--arch arm64 --arch x86_64)
fi

echo "Building (release)… The first build takes a few minutes."
swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN_DIR="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"

APP="build/Listy.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Listy" "$APP/Contents/MacOS/Listy"
cp Support/Info.plist "$APP/Contents/Info.plist"
cp Support/Icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Support/PrivacyInfo.xcprivacy "$APP/Contents/Resources/PrivacyInfo.xcprivacy"
# The app's own sounds (made by scripts/make-sounds.py).
mkdir -p "$APP/Contents/Resources/Sounds"
cp Support/Sounds/*.caf "$APP/Contents/Resources/Sounds/"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# The public half of the developer's signing key, so the app can check tester codes (it can't make them).
# Made by Listy Codes on the developer's Mac; the private half never leaves that Mac.
if [ -s Support/access-public-key.txt ]; then
    /usr/libexec/PlistBuddy -c "Set :ListyAccessKey $(tr -d ' \n\r' < Support/access-public-key.txt)" "$APP/Contents/Info.plist"
else
    echo "note: Support/access-public-key.txt is missing, so this build can't be unlocked (sample-data mode still works)." >&2
fi
# Leave out the internal names that make the program easier to take apart.
strip -x "$APP/Contents/MacOS/Listy" 2>/dev/null || true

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
    # Ad-hoc signature so macOS can remember Calendar permission and Keychain access.
    codesign --force --sign - "$APP"
fi
codesign --verify --strict "$APP"

echo ""
echo "Done: $APP"
