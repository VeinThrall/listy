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

# The newest SDK older than the Mac's own (for the case below), from the same SDKs folder.
older_sdk() {
    local dir current best="" bestv=0 s v
    dir="$(dirname "$(xcrun --sdk macosx --show-sdk-path 2>/dev/null)")"
    current="$(xcrun --sdk macosx --show-sdk-version 2>/dev/null | cut -d. -f1)"
    [ -n "$current" ] || return 1
    for s in "$dir"/MacOSX[0-9]*.sdk; do
        [ -d "$s" ] || continue
        v="$(basename "$s" .sdk | sed 's/^MacOSX//' | cut -d. -f1)"
        case "$v" in ''|*[!0-9]*) continue ;; esac
        if [ "$v" -lt "$current" ] && [ "$v" -gt "$bestv" ]; then best="$s"; bestv="$v"; fi
    done
    [ -n "$best" ] && echo "$best"
}

BUILD_LOG="$(mktemp "${TMPDIR:-/tmp}/listy-build.XXXXXX")"
trap 'rm -f "$BUILD_LOG"' EXIT
build() {
    swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} 2>&1 | tee "$BUILD_LOG"
    return "${PIPESTATUS[0]}"
}

echo "Building (release)… The first build takes a few minutes."
if ! build; then
    # macOS 27's SDK builds SwiftUI's @State with a macro whose plugin comes only with Xcode, not with the free
    # Command Line Tools. Those tools still include the SDK before it, so build against that one instead.
    grep -q "SwiftUIMacros" "$BUILD_LOG" || exit 1
    if ! older="$(older_sdk)"; then
        echo ""
        echo "This Mac's newest SDK needs Xcode to build SwiftUI apps, and there's no older SDK beside it."
        echo "Install Xcode from the App Store, or install Listy from Listy.dmg instead."
        exit 1
    fi
    echo ""
    echo "This Mac's newest SDK needs Xcode for SwiftUI. Building with $(basename "$older") instead…"
    export SDKROOT="$older"
    rm -rf .build
    build || exit 1
fi
BIN_DIR="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"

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
