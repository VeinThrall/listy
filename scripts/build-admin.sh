#!/bin/bash
# Builds "Listy Admin.app" into ./build (and a zip of it). It makes invites for testers and signs you in to Listy as
# the admin. For your own Mac only: it is never published for testers.
set -euo pipefail
cd "$(dirname "$0")/.."

ARCH_FLAGS=()
if [ "${UNIVERSAL:-0}" = "1" ]; then
    ARCH_FLAGS=(--arch arm64 --arch x86_64)
fi

swift build -c release --product ListyAdmin ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN_DIR="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"
# Invites are for the release this is built with.
RELEASE="$(/usr/libexec/PlistBuddy -c 'Print :ListyRelease' Support/Info.plist)"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' Support/Info.plist)"

APP="build/Listy Admin.app"
rm -rf "$APP" "build/Listy Codes.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/ListyAdmin" "$APP/Contents/MacOS/ListyAdmin"
cp Support/Icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# (Its hidden name is still "codes", from when it was called Listy Codes, so your settings carry over.)
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>ListyAdmin</string>
    <key>CFBundleIdentifier</key><string>local.listy.codes</string>
    <key>CFBundleName</key><string>Listy Admin</string>
    <key>CFBundleDisplayName</key><string>Listy Admin</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>2.0</string>
    <key>CFBundleVersion</key><string>$BUILD</string>
    <key>ListyRelease</key><string>$RELEASE</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSDocumentsFolderUsageDescription</key><string>Listy Admin saves the update notice in Documents, Project Listy.</string>
    <key>NSHumanReadableCopyright</key><string>For the person who makes Listy only. Do not share.</string>
</dict>
</plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null
strip -x "$APP/Contents/MacOS/ListyAdmin" 2>/dev/null || true
codesign --force --sign - "$APP"
rm -f build/Listy-Admin.zip
(cd build && ditto -c -k --keepParent "Listy Admin.app" "Listy-Admin.zip")
echo "Done: $APP"
