#!/bin/bash
# Builds "Listy Codes.app", the developer's tool for tester codes, into ./build (and a zip of it).
# It is for the developer's own Mac only: it is never published for testers.
set -euo pipefail
cd "$(dirname "$0")/.."

ARCH_FLAGS=()
if [ "${UNIVERSAL:-0}" = "1" ]; then
    ARCH_FLAGS=(--arch arm64 --arch x86_64)
fi

swift build -c release --product ListyCodes ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN_DIR="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"

APP="build/Listy Codes.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/ListyCodes" "$APP/Contents/MacOS/ListyCodes"
cp Support/Icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>ListyCodes</string>
    <key>CFBundleIdentifier</key><string>local.listy.codes</string>
    <key>CFBundleName</key><string>Listy Codes</string>
    <key>CFBundleDisplayName</key><string>Listy Codes</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSHumanReadableCopyright</key><string>For the Listy developer only. Do not share.</string>
</dict>
</plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null
strip -x "$APP/Contents/MacOS/ListyCodes" 2>/dev/null || true
codesign --force --sign - "$APP"
rm -f build/Listy-Codes.zip
(cd build && ditto -c -k --keepParent "Listy Codes.app" "Listy-Codes.zip")
echo "Done: $APP"
