#!/bin/bash
# Builds "Listy Admin.app" into ./build. It makes invites for testers and signs the update notice.
# For your own Mac only: it's a separate app, it is never published, and nothing of it is in Listy.
set -euo pipefail
cd "$(dirname "$0")/.."

. scripts/swift-release.sh
cd Admin
build_release || exit 1
cd ..
# Invites are for the release this is built with.
RELEASE="$(/usr/libexec/PlistBuddy -c 'Print :ListyRelease' Support/Info.plist)"
# The public half of the key Listy trusts, so Listy Admin can tell when the key on this Mac is another one.
TRUSTED="$(tr -d ' \n\r' < Support/access-public-key.txt)"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' Support/Info.plist)"

APP="build/Listy Admin.app"
rm -rf "$APP" "build/Listy Codes.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/ListyAdmin" "$APP/Contents/MacOS/ListyAdmin"
cp Support/Icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# (A hidden name of its own. It used to share "local.listy.codes" with the old Listy Codes, and macOS mixed the two up.)
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>ListyAdmin</string>
    <key>CFBundleIdentifier</key><string>local.listy.admin</string>
    <key>CFBundleName</key><string>Listy Admin</string>
    <key>CFBundleDisplayName</key><string>Listy Admin</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>3.0</string>
    <key>CFBundleVersion</key><string>$BUILD</string>
    <key>ListyRelease</key><string>$RELEASE</string>
    <key>ListyAccessKey</key><string>$TRUSTED</string>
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
# (With the hardened runtime, so other programs can't slip their code into the app that may use your signing key.)
codesign --force --options runtime --sign - "$APP"
codesign --verify --strict "$APP"
echo "Done: $APP"
