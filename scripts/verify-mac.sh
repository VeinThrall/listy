#!/bin/bash
# Release checks on a real Mac. Run by the GitHub build on several macOS versions before anything is published:
#   ./scripts/verify-mac.sh build/Listy.dmg "build/Install Listy.command" 1.1.0
# It mounts the disk image, inspects the app the way macOS does, installs it, opens it three times,
# runs the app's built-in self-test three times, then installs, updates and removes it with the one-file installer.
# Every check prints PASS or FAIL; the script exits with an error if any check failed.
set -uo pipefail

DMG="${1:?disk image}"
INSTALLER="${2:?one-file installer}"
VERSION="${3:?expected version}"
OUT="${VERIFY_OUT:-build/verify}"
APP_NAME="Listy"
BUNDLE_ID="local.listy.app"
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
mkdir -p "$OUT/screens"
REPORT="$OUT/report.txt"
: > "$REPORT"
PASS=0
FAIL=0

log() { echo "$*" | tee -a "$REPORT"; }
section() { log ""; log "== $*"; }
# t "what is checked" command [args…]   — PASS when the command succeeds
t() {
    local name="$1"; shift
    if "$@" >/dev/null 2>&1; then PASS=$((PASS + 1)); log "PASS $name"; else FAIL=$((FAIL + 1)); log "FAIL $name"; fi
}
# eq "what is checked" actual expected
eq() {
    if [ "$2" = "$3" ]; then PASS=$((PASS + 1)); log "PASS $1"; else FAIL=$((FAIL + 1)); log "FAIL $1  (got '$2', want '$3')"; fi
}
# show FILE — copies a step's own output into the log, without colour codes, so it can be read from the run page.
show() { log "---- $(basename "$1") (last 40 lines)"; LC_ALL=C sed -E 's/\x1b\[[0-9;]*m//g' "$1" | LC_ALL=C grep -v '^Compiling\|^\[[0-9]*/[0-9]*\]' | tail -40 | LC_ALL=C sed 's/^/    | /' | tee -a "$REPORT"; }
# snap NAME — screenshot, also printed into the log as a small JPEG in base64 so it can be viewed from the log alone.
snap() {
    screencapture -x "$OUT/screens/$1.png" >/dev/null 2>&1 || return 0
    sips -Z 1000 -s format jpeg -s formatOptions 55 "$OUT/screens/$1.png" --out "$OUT/screens/$1.jpg" >/dev/null 2>&1 || return 0
    echo "SCREENSHOT-BEGIN $1"; base64 -b 120 -i "$OUT/screens/$1.jpg"; echo "SCREENSHOT-END $1"
}
plist() { /usr/libexec/PlistBuddy -c "Print :$2" "$1" 2>/dev/null; }
app_running() { pgrep -x Listy >/dev/null 2>&1; }
stop_app() {
    pkill -TERM -x Listy >/dev/null 2>&1
    for _ in $(seq 1 15); do app_running || return 0; sleep 1; done
    return 1
}
crash_reports() { ls "$HOME/Library/Logs/DiagnosticReports" /Library/Logs/DiagnosticReports 2>/dev/null | grep -c "Listy" || true; }

# A tiny helper that counts on-screen windows owned by the app (no extra permissions needed).
WINCOUNT="$OUT/wincount"
cat > "$OUT/wincount.swift" <<'SWIFT'
import CoreGraphics
import Foundation
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
var n = 0
for w in list {
    guard (w[kCGWindowOwnerName as String] as? String) == "Listy" || (w[kCGWindowOwnerName as String] as? String) == "Listy",
          (w[kCGWindowLayer as String] as? Int) == 0,
          let b = w[kCGWindowBounds as String] as? [String: Any],
          let width = b["Width"] as? Double, let height = b["Height"] as? Double, width >= 600, height >= 400 else { continue }
    n += 1
}
print(n)
SWIFT
swiftc -O "$OUT/wincount.swift" -o "$WINCOUNT" >/dev/null 2>&1
window_shown() { [ "$("$WINCOUNT" 2>/dev/null || echo 0)" -ge 1 ]; }
no_window() { [ "$("$WINCOUNT" 2>/dev/null || echo x)" = "0" ]; }
wait_for() { # wait_for seconds command…
    local s="$1"; shift
    for _ in $(seq 1 "$s"); do "$@" && return 0; sleep 1; done
    return 1
}

section "This Mac"
log "macOS $(sw_vers -productVersion) ($(sw_vers -buildVersion)) · $(uname -m) · $(sysctl -n machdep.cpu.brand_string 2>/dev/null)"
log "Disk image SHA-256: $(shasum -a 256 "$DMG" | cut -d' ' -f1)"

# ---------------------------------------------------------------------------------------------------------
section "1. The disk image"
t "Disk image exists" test -f "$DMG"
t "Disk image is larger than 1 MB" test "$(stat -f %z "$DMG")" -gt 1000000
t "macOS can read the disk image" hdiutil imageinfo "$DMG"
eq "Disk image is compressed (UDZO)" "$(hdiutil imageinfo "$DMG" 2>/dev/null | awk -F': ' '/^Format:/ {print $2}')" "UDZO"
t "Disk image checksum verifies" hdiutil verify "$DMG"
MNT="$(mktemp -d /tmp/listy-dmg.XXXX)"
t "Disk image opens (mounts)" hdiutil attach "$DMG" -nobrowse -readonly -mountpoint "$MNT"
eq "Volume is named \"$APP_NAME\"" "$(diskutil info "$MNT" 2>/dev/null | awk -F': *' '/Volume Name/ {print $2}')" "$APP_NAME"
t "Disk image holds the app" test -d "$MNT/$APP_NAME.app"
eq "Disk image has the Applications shortcut to drag onto" "$(readlink "$MNT/Applications")" "/Applications"
t "Disk image has the \"Read me first\" note" test -s "$MNT/Read me first.txt"
eq "Disk image holds nothing else" "$(ls "$MNT" | grep -vc -e "^$APP_NAME.app$" -e '^Applications$' -e '^Read me first.txt$')" "0"

# ---------------------------------------------------------------------------------------------------------
section "2. The app, as macOS sees it"
A="$MNT/$APP_NAME.app"
INFO="$A/Contents/Info.plist"
t "Info.plist is valid" plutil -lint "$INFO"
eq "Bundle identifier" "$(plist "$INFO" CFBundleIdentifier)" "$BUNDLE_ID"
eq "Program name" "$(plist "$INFO" CFBundleExecutable)" "Listy"
eq "App name" "$(plist "$INFO" CFBundleName)" "$APP_NAME"
eq "Bundle type" "$(plist "$INFO" CFBundlePackageType)" "APPL"
eq "Version" "$(plist "$INFO" CFBundleShortVersionString)" "$VERSION"
t "Build number is set" test -n "$(plist "$INFO" CFBundleVersion)"
eq "Info.plist format version" "$(plist "$INFO" CFBundleInfoDictionaryVersion)" "6.0"
# Invites: the release this is, and the admin's public key (when the project has one).
eq "Beta release name" "$(plist "$INFO" ListyRelease)" "$(/usr/libexec/PlistBuddy -c 'Print :ListyRelease' Support/Info.plist 2>/dev/null)"
if [ -s Support/access-public-key.txt ]; then
    eq "The app carries the admin's public key, so it can check invites" "$(plist "$INFO" ListyAccessKey)" "$(tr -d ' \n\r' < Support/access-public-key.txt)"
fi
t "Nothing of Listy Admin is in the app" ./scripts/check-separate.sh "$A"
eq "Minimum macOS" "$(plist "$INFO" LSMinimumSystemVersion)" "14.0"
eq "Icon file named" "$(plist "$INFO" CFBundleIconFile)" "AppIcon"
eq "Principal class" "$(plist "$INFO" NSPrincipalClass)" "NSApplication"
eq "Sharp on Retina screens" "$(plist "$INFO" NSHighResolutionCapable)" "true"
eq "App Store category" "$(plist "$INFO" LSApplicationCategoryType)" "public.app-category.education"
t "Calendar permission text (macOS 14)" test -n "$(plist "$INFO" NSCalendarsFullAccessUsageDescription)"
t "Calendar permission text (older)" test -n "$(plist "$INFO" NSCalendarsUsageDescription)"
eq "Link scheme for the widget" "$(plist "$INFO" "CFBundleURLTypes:0:CFBundleURLSchemes:0")" "listy"
EXE="$A/Contents/MacOS/Listy"
t "Program exists and can run" test -x "$EXE"
t "Program is a Mac app (Mach-O)" sh -c "file '$EXE' | grep -q Mach-O"
ARCHS="$(lipo -archs "$EXE" 2>/dev/null)"
t "Runs natively on Apple silicon (arm64)" sh -c "echo '$ARCHS' | grep -qw arm64"
t "Runs natively on Intel (x86_64)" sh -c "echo '$ARCHS' | grep -qw x86_64"
for arch in arm64 x86_64; do
    minos="$(vtool -arch "$arch" -show-build "$EXE" 2>/dev/null | awk '/minos/ {print $2; exit}')"
    eq "Built for macOS 14 or later ($arch)" "$minos" "14.0"
done
LIBS="$( { otool -arch arm64 -L "$EXE" | tail -n +2; otool -arch x86_64 -L "$EXE" | tail -n +2; } | awk '{print $1}' | sort -u)"
log "info: linked libraries: $(echo "$LIBS" | tr '\n' ' ')"
t "Uses only Apple's own frameworks" sh -c "echo '$LIBS' | grep -v -e '^/System/Library/' -e '^/usr/lib/' | grep -q . && exit 1 || exit 0"
t "Uses no private Apple frameworks" sh -c "echo '$LIBS' | grep -q PrivateFrameworks && exit 1 || exit 0"
eq "PkgInfo" "$(cat "$A/Contents/PkgInfo" 2>/dev/null)" "APPL????"
t "Icon file present" test -s "$A/Contents/Resources/AppIcon.icns"
ICONSET="$(mktemp -d)/AppIcon.iconset"
t "Icon opens in Apple's icon tool" iconutil -c iconset "$A/Contents/Resources/AppIcon.icns" -o "$ICONSET"
eq "Icon has the 1024-pixel image" "$(sips -g pixelWidth "$ICONSET/icon_512x512@2x.png" 2>/dev/null | awk '/pixelWidth/ {print $2}')" "1024"
t "Icon has the 16-pixel image" test -s "$ICONSET/icon_16x16.png"
t "Privacy manifest is valid" plutil -lint "$A/Contents/Resources/PrivacyInfo.xcprivacy"
eq "Privacy manifest: no tracking" "$(plist "$A/Contents/Resources/PrivacyInfo.xcprivacy" NSPrivacyTracking)" "false"
t "Code signature is valid" codesign --verify --strict --deep "$A"
eq "Signature identifier" "$(codesign -dv "$A" 2>&1 | awk -F= '/^Identifier=/ {print $2}')" "$BUNDLE_ID"
t "Hardened runtime is on" sh -c "codesign -dv '$A' 2>&1 | grep -q 'flags=.*runtime'"
t "It has only the calendar permission, and no way round the hardened runtime" sh -c "[ \"\$(codesign -d --entitlements - --xml '$A' 2>/dev/null | grep -o '<key>[^<]*</key>')\" = '<key>com.apple.security.personal-information.calendars</key>' ]"
t "Signature covers the Info.plist" sh -c "codesign -dv '$A' 2>&1 | grep -q 'Info.plist entries='"
t "App is smaller than 50 MB" test "$(du -sk "$A" | cut -f1)" -lt 51200
log "info: Gatekeeper says: $(spctl -a -vv "$A" 2>&1 | tr '\n' ' ')(expected for an app not notarized by a paid Apple account)"

# ---------------------------------------------------------------------------------------------------------
section "3. Installing from the disk image (drag to Applications)"
DEST="/Applications/$APP_NAME.app"
rm -rf "$DEST"
t "Copied to Applications" ditto "$A" "$DEST"
t "Signature still valid after copying" codesign --verify --strict "$DEST"
t "Disk image closes (ejects)" hdiutil detach "$MNT"
"$LSREG" -f "$DEST" >/dev/null 2>&1
t "macOS knows the app (Launch Services)" sh -c "'$LSREG' -dump 2>/dev/null | grep -q '$BUNDLE_ID'"

# ---------------------------------------------------------------------------------------------------------
section "4. The app's built-in self-test, 3 runs"
for run in 1 2 3; do
    "$DEST/Contents/MacOS/Listy" --self-test > "$OUT/selftest-$run.txt" 2>&1
    code=$?
    eq "Self-test run $run finishes with every check passing" "$code" "0"
    n="$(grep -c '^PASS ' "$OUT/selftest-$run.txt")"
    t "Self-test run $run ran more than 100 checks ($n)" test "$n" -gt 100
    grep '^FAIL ' "$OUT/selftest-$run.txt" | sed 's/^/  self-test /' | tee -a "$REPORT"
done
SELF_N="$(grep -c '^PASS ' "$OUT/selftest-1.txt")"

# ---------------------------------------------------------------------------------------------------------
section "5. Opening the app, 3 times"
before_crashes="$(crash_reports)"
for round in 1 2 3; do
    open "$DEST"
    t "Round $round: app starts" wait_for 30 app_running
    t "Round $round: its window appears" wait_for 30 window_shown
    sleep 10
    t "Round $round: still running 10 seconds later" app_running
    snap "round-$round"
    t "Round $round: quits cleanly" stop_app
done
open "listy://open"
t "The listy:// link opens the app" wait_for 30 app_running
t "Quits after opening by link" stop_app
LOOK_WAIT=6 "$(dirname "$0")/open-every-page.sh" "$DEST" > /tmp/every-page.txt 2>&1; pages=$?
cat /tmp/every-page.txt
t "Opens straight onto every page, and stays open" test "$pages" -eq 0
eq "No crash reports" "$(crash_reports)" "$before_crashes"
[ "$(crash_reports)" != "$before_crashes" ] && python3 "$(dirname "$0")/crashdump.py" | tee -a "$REPORT"

# ---------------------------------------------------------------------------------------------------------
section "5b. Every screen opens (sample data, no accounts), and sticky notes reach the desktop"
NOTECOUNT="$OUT/notecount"
cat > "$OUT/notecount.swift" <<'SWIFT'
import CoreGraphics
import Foundation
// Desktop notes, the desktop rail and the desktop spike are borderless windows above the desktop picture: count the
// app's windows that aren't on the normal window layer and are at least note-sized (the menu bar icon is much shorter).
// With an argument, counts one kind, told apart by size: "notes" (tasks on the desktop, 404 x 412 with the room they
// swing in), "printers" (the receipt printer, 520 x 690), "rails" (wider than 600; "tall" ones hold two rails or more),
// "spikes" (about 200 wide) and "receipts" (torn-off receipts and a task's card: anything in between). With
// "lists" is the one lined note (446 x 642, with room for its longest list). With
// the shortcut everything comes in front: "front" counts the paper that did, "bars" the quick bar (680 x 500). "tabs" is the
// paper tab at the screen's edge (250 x 114). DeskTests keeps the exact sizes honest.
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
var ids = [CGDirectDisplayID](repeating: 0, count: 8), found: UInt32 = 0
CGGetActiveDisplayList(8, &ids, &found)
let screens = ids.prefix(Int(found)).map { CGDisplayBounds($0) }
var notes = 0, lists = 0, rails = 0, tall = 0, spikes = 0, slips = 0, printers = 0, receipts = 0, bars = 0, tabs = 0, front = 0
for w in list {
    let owner = w[kCGWindowOwnerName as String] as? String ?? ""
    guard owner == "Listy",
          (w[kCGWindowLayer as String] as? Int ?? 0) != 0,
          let b = w[kCGWindowBounds as String] as? [String: Any],
          let width = b["Width"] as? Double, let height = b["Height"] as? Double else { continue }
    let inFront = (w[kCGWindowLayer as String] as? Int ?? 0) > 20
    // The Undo slip after Done: about 236 x 70.
    if height >= 50, height < 110, width >= 200, width <= 300 { slips += 1; continue }
    if abs(width - 250) < 1, abs(height - 114) < 1 { tabs += 1; continue }
    guard width >= 150, height >= 120 else { continue }
    // (What dims everything else on a screen while the paper's in front.)
    if screens.contains(where: { width >= $0.width && height >= $0.height }) { continue }
    if abs(width - 680) < 1, abs(height - 500) < 1 { bars += 1; continue }
    if inFront { front += 1 }
    if abs(width - 404) < 1, abs(height - 412) < 1 { notes += 1 }
    else if abs(width - 446) < 1, abs(height - 642) < 1 { lists += 1 }
    else if abs(width - 520) < 1, abs(height - 690) < 1 { printers += 1 }
    else if width > 600 {
        rails += 1
        if height > 700 { tall += 1 }
    }
    else if width > 240 { receipts += 1 }
    else { spikes += 1 }
}
switch CommandLine.arguments.dropFirst().first ?? "all" {
case "notes": print(notes)
case "lists": print(lists)
case "rails": print(rails)
case "spikes": print(spikes)
case "slips": print(slips)
case "printers": print(printers)
case "receipts": print(receipts)
case "tall": print(tall)
case "front": print(front)
case "bars": print(bars)
case "tabs": print(tabs)
default: print(notes + rails + spikes)
}
SWIFT
swiftc -O "$OUT/notecount.swift" -o "$NOTECOUNT" >/dev/null 2>&1
# desk_is NOTES RAILS SPIKES — the desktop shows exactly that many of each.
desk_is() {
    [ "$("$NOTECOUNT" notes 2>/dev/null || echo x)" = "$1" ] && [ "$("$NOTECOUNT" rails 2>/dev/null || echo x)" = "$2" ] &&
        [ "$("$NOTECOUNT" spikes 2>/dev/null || echo x)" = "$3" ]
}
desk_now() { echo "$("$NOTECOUNT" notes) notes, $("$NOTECOUNT" rails) rail, $("$NOTECOUNT" spikes) spike"; }
undo_slips_are() { [ "$("$NOTECOUNT" slips 2>/dev/null || echo x)" = "$1" ]; }
# printer_is PRINTERS RECEIPTS SPIKES — the receipt printer, receipts torn off it, and the spike.
printer_is() {
    [ "$("$NOTECOUNT" printers 2>/dev/null || echo x)" = "$1" ] && [ "$("$NOTECOUNT" receipts 2>/dev/null || echo x)" = "$2" ] &&
        [ "$("$NOTECOUNT" spikes 2>/dev/null || echo x)" = "$3" ]
}
printer_now() { echo "$("$NOTECOUNT" printers) printer, $("$NOTECOUNT" receipts) receipts, $("$NOTECOUNT" spikes) spike"; }
events_have() { grep -q "$1" "$EVENTS" 2>/dev/null; }
events_lack() { ! events_have "$1"; }
events_count() { local n; n="$(grep -c "$1" "$EVENTS" 2>/dev/null)"; echo "${n:-0}"; }
# there_are KIND NUMBER — any other kind of the app's windows.
there_are() { [ "$("$NOTECOUNT" "$1" 2>/dev/null || echo x)" = "$2" ]; }
# look_for SECONDS command… — like wait_for, but looks five times a second, for something that's soon over.
look_for() {
    local n=$(($1 * 5)); shift
    for _ in $(seq 1 "$n"); do "$@" && return 0; sleep 0.2; done
    return 1
}
data_before="$(ls -A "$HOME/Library/Application Support/Listy" 2>/dev/null | sort | tr '\n' ' ')"
before_crashes="$(crash_reports)"
for page in today orders calendar prep report connections; do
    open -n "$DEST" --args --demo --demo-page "$page"
    t "Screen '$page': app starts" wait_for 30 app_running
    t "Screen '$page': its window appears" wait_for 30 window_shown
    sleep 4
    t "Screen '$page': still running after 4 seconds" app_running
    t "Screen '$page': quits cleanly" stop_app
done
# The spike: three Dones fill it to seven, and the lighter must burn it (the app notes it in a demo log).
EVENTS="$(getconf DARWIN_USER_TEMP_DIR)listy-demo-events.log"
rm -f "$EVENTS"
open -n "$DEST" --args --demo --demo-page orders --demo-serve 3
t "Spike: the Tasks page opens" wait_for 30 app_running
sleep 14
t "Spike: three Dones fill it to seven and the lighter burns all seven" grep -q "spike burned 7" "$EVENTS"
t "Spike: quits cleanly" stop_app
rm -f "$EVENTS"
open -n "$DEST" --args --demo --demo-page orders --demo-spike 6
t "Spike: the Tasks page opens with a full spike" wait_for 30 app_running
sleep 10
t "Spike: a spike that's already full burns as soon as the page opens" grep -q "spike burned" "$EVENTS"
t "Spike: quits cleanly (2)" stop_app
# Your tasks on the desktop. The demo has 4 tasks of your own; --demo-desk-count 2 adds the next 2 school tasks.
# Sticky notes burn when they're done. The spike belongs to the rail, so with notes only there isn't one.
rm -f "$EVENTS"
open -n "$DEST" --args --demo --demo-page today --demo-desk --demo-desk-only --demo-desk-count 2
t "Desktop, sticky notes: 6 notes appear (4 of yours + 2 from school), and no spike" wait_for 30 desk_is 6 0 0
log "     desktop now: $(desk_now)"
sleep 2
snap "desk-sticky-notes"
t "Desktop, sticky notes: quits cleanly" stop_app
open -n "$DEST" --args --demo --demo-page today --demo-desk --demo-desk-only --demo-desk-count 2 --demo-finish
t "Desktop, sticky notes: the app starts (Done comes 2.5 seconds in)" wait_for 30 app_running
t "Desktop, sticky notes: after Done, an Undo slip comes up" wait_for 15 undo_slips_are 1
t "Desktop, sticky notes: the Undo slip goes away by itself" wait_for 15 undo_slips_are 0
t "Desktop, sticky notes: Done burns the note" events_have "desk note burned"
# Only the next 2 school tasks are notes here, so the next one takes the free spot: still 6 notes.
t "Desktop, sticky notes: the next school task takes the free spot (6 notes)" desk_is 6 0 0
t "Desktop, sticky notes: quits cleanly (2)" stop_app
rm -f "$EVENTS"
open -n "$DEST" --args --demo --demo-page today --demo-desk --demo-desk-view both --demo-desk-only --demo-finish
t "Desktop, rail + notes, Done: the app starts (Done on your first note comes 2.5 seconds in)" wait_for 30 app_running
t "Desktop, rail + notes, Done: your note burns away (3 of your 4 notes left)" wait_for 20 desk_is 3 1 1
t "Desktop, rail + notes, Done: it burned" events_have "desk note burned"
t "Desktop, rail + notes, Done: and nothing went on the spike" events_lack "desk ticket spiked"
t "Desktop, rail + notes, Done: quits cleanly" stop_app
rm -f "$EVENTS"
open -n "$DEST" --args --demo --demo-page today --demo-desk --demo-desk-view both --demo-desk-only --demo-finish --demo-undo
t "Desktop, Undo: the app starts (Done, then Undo a few seconds later)" wait_for 30 app_running
t "Desktop, Undo: Done takes your note away (3 left)" look_for 20 desk_is 3 1 1
t "Desktop, Undo: Undo brings it back (4 again)" wait_for 20 desk_is 4 1 1
t "Desktop, Undo: Undo was pressed" events_have "undo pressed"
t "Desktop, Undo: quits cleanly" stop_app
rm -f "$EVENTS"
open -n "$DEST" --args --demo --demo-page today --demo-desk --demo-desk-only --demo-desk-count 2 --demo-write
t "Desktop, sticky notes: the app starts (a click on the first note comes 2.5 seconds in)" wait_for 30 app_running
t "Desktop, sticky notes: clicking a note opens it for writing" wait_for 15 events_have "desk note writing"
sleep 1
snap "desk-note-writing"
t "Desktop, sticky notes: quits cleanly (3)" stop_app
# The other style of notes: one lined list with all of them.
rm -f "$EVENTS"
open -n "$DEST" --args --demo --demo-page today --demo-desk --demo-notes-style list --demo-desk-only --demo-finish --demo-undo
t "Desktop, one list: it appears, in place of the notes" wait_for 30 there_are lists 1
t "Desktop, one list: no notes, rail or spike" desk_is 0 0 0
t "Desktop, one list: Done crosses the first task out and takes it off" wait_for 20 events_have "desk list ticked"
t "Desktop, one list: an Undo slip comes up, and Undo is pressed" wait_for 20 events_have "undo pressed"
sleep 1
snap "desk-list"
t "Desktop, one list: quits cleanly" stop_app
rm -f "$EVENTS"
open -n "$DEST" --args --demo --demo-page today --demo-desk --demo-desk-view both --demo-notes-style list --demo-desk-only --demo-write
t "Desktop, rail + one list: the list, the rail and the spike" wait_for 30 there_are lists 1
t "Desktop, rail + one list: with the rail and its spike" wait_for 10 desk_is 0 1 1
t "Desktop, rail + one list: its last line opens for a new task" wait_for 15 events_have "desk list writing"
sleep 1
snap "desk-list-writing"
t "Desktop, rail + one list: quits cleanly" stop_app
rm -f "$EVENTS"
open -n "$DEST" --args --demo --demo-page today --demo-desk --demo-desk-view rail --demo-desk-only --demo-finish
t "Desktop, rail: the rail appears with its spike (no notes)" wait_for 30 desk_is 0 1 1
log "     desktop now: $(desk_now)"
t "Desktop, rail: Done sends the first ticket onto the spike" wait_for 20 events_have "desk ticket spiked"
t "Desktop, rail: an Undo slip comes up" wait_for 10 undo_slips_are 1
sleep 1
snap "desk-rail"
t "Desktop, rail: the rail and the spike are still there" desk_is 0 1 1
t "Desktop, rail: quits cleanly" stop_app
rm -f "$EVENTS"
open -n "$DEST" --args --demo --demo-page today --demo-desk --demo-desk-view rail --demo-desk-only --demo-write
t "Desktop, rail: the rail appears" wait_for 30 desk_is 0 1 1
t "Desktop, rail: clicking a ticket opens it for writing" wait_for 15 events_have "ticket writing"
sleep 1
snap "desk-rail-writing"
t "Desktop, rail: quits cleanly (2)" stop_app
# Two rails, one under the other, in the two chef's looks. (They share one window.)
for look in board whites; do
    open -n "$DEST" --args --demo --demo-page orders --demo-desk --demo-desk-view rail --demo-desk-only --demo-rails 2 --demo-rail-look "$look"
    t "Rail look '$look': two rails on the desktop, one under the other" wait_for 30 there_are tall 1
    t "Rail look '$look': with the spike" desk_is 0 1 1
    sleep 2
    snap "rail-look-$look"
    t "Rail look '$look': still running" app_running
    t "Rail look '$look': quits cleanly" stop_app
done
open -n "$DEST" --args --demo --demo-page today --demo-desk --demo-desk-view both --demo-desk-only
t "Desktop, rail + notes: the rail, your 4 tasks as notes, and the spike" wait_for 30 desk_is 4 1 1
log "     desktop now: $(desk_now)"
sleep 2
snap "desk-both"
t "Desktop, rail + notes: quits cleanly" stop_app
open -n "$DEST" --args --demo --demo-page today
t "Desktop off: the app starts" wait_for 30 window_shown
sleep 3
t "Desktop off: nothing on the desktop" desk_is 0 0 0
t "Desktop off: no receipt printer either" printer_is 0 0 0
t "Desktop off: quits cleanly" stop_app
# Without opening Listy: the paper tab at the screen's edge slides out with the next task.
rm -f "$EVENTS"
open -n "$DEST" --args --demo --demo-page today --demo-desk-only --demo-peek-tab
t "Paper tab: it's at the screen's edge" wait_for 30 there_are tabs 1
t "Paper tab: it slides out" wait_for 10 events_have "peek tab out"
t "Paper tab: the shortcut has keys of its own" events_have "peek shortcut [ls]"
sleep 1
snap "peek-tab"
t "Paper tab: quits cleanly" stop_app
# The shortcut (the demo presses it by itself): every note, the rail and the spike come in front, with the quick bar.
rm -f "$EVENTS"
open -n "$DEST" --args --demo --demo-page today --demo-desk --demo-desk-view both --demo-desk-only --demo-peek
t "Everything in front: it comes up" wait_for 30 events_have "peek up"
t "Everything in front: the quick bar is there" wait_for 10 there_are bars 1
t "Everything in front: so are your 4 notes, the rail and the spike" wait_for 10 there_are front 6
log "     in front now: $("$NOTECOUNT" front), and the desktop has $(desk_now)"
sleep 1
snap "peek"
t "Everything in front: still running" app_running
t "Everything in front: quits cleanly" stop_app
# One task on a card of its own.
rm -f "$EVENTS"
open -n "$DEST" --args --demo --demo-page today --demo-quiet --demo-card quiz
t "Task card: it opens by itself" wait_for 30 events_have "task card open"
t "Task card: it's in front (1 card)" wait_for 10 there_are front 1
sleep 1
snap "task-card"
t "Task card: no window came up with it" no_window
t "Task card: still running" app_running
t "Task card: quits cleanly" stop_app
# Opened by macOS when you log in, behind whatever you're doing: the paper is up, and no window is in your way.
open -n -g "$DEST" --args --demo --demo-quiet --demo-desk --demo-desk-view rail
t "Opened at login: the rail is on the desktop" wait_for 30 desk_is 0 1 1
sleep 3
t "Opened at login: no window in your way" no_window
t "Opened at login: still running" app_running
t "Opened at login: quits cleanly" stop_app
# The receipt printer: today's receipt with four lines, PRINT for the totals, rip it off, spike it.
rm -f "$EVENTS"
open -n "$DEST" --args --demo --demo-page today --demo-printer --demo-receipt --demo-desk-only
t "Receipt printer: the printer appears, with the spike for its receipts" wait_for 30 printer_is 1 0 1
log "     desktop now: $(printer_now)"
t "Receipt printer: no task notes or rail with the desktop off" desk_is 0 0 1
sleep 3
snap "printer"
t "Receipt printer: still running" app_running
t "Receipt printer: quits cleanly" stop_app
rm -f "$EVENTS"
open -n "$DEST" --args --demo --demo-page today --demo-printer --demo-receipt --demo-desk-only --demo-print --demo-tear
t "Receipt printer, PRINT: the app starts" wait_for 30 app_running
t "Receipt printer, PRINT: the totals print" wait_for 20 events_have "receipt printed"
sleep 1
snap "printer-printed"
t "Receipt printer, rip it off: the receipt comes off" wait_for 20 events_have "receipt torn"
t "Receipt printer, rip it off: it lies on the desktop (1 receipt)" wait_for 10 printer_is 1 1 1
log "     desktop now: $(printer_now)"
sleep 2
snap "printer-torn"
t "Receipt printer, rip it off: quits cleanly" stop_app
rm -f "$EVENTS"
open -n "$DEST" --args --demo --demo-page today --demo-printer --demo-receipt --demo-desk-only --demo-print --demo-tear --demo-spike-receipt
t "Receipt printer, spike it: the app starts" wait_for 30 app_running
t "Receipt printer, spike it: it goes onto the spike" wait_for 25 events_have "receipt spiked"
t "Receipt printer, spike it: it's gone from the desktop (0 receipts)" wait_for 10 printer_is 1 0 1
sleep 2
snap "printer-spiked"
t "Receipt printer, spike it: quits cleanly" stop_app
rm -f "$EVENTS"
open -n "$DEST" --args --demo --demo-page today --demo-printer --demo-receipt --demo-desk-only --demo-print --demo-tear --demo-burn-receipt
t "Receipt printer, burn it: the app starts" wait_for 30 app_running
t "Receipt printer, burn it: the receipt comes off first" wait_for 20 events_have "receipt torn"
sleep 3
snap "printer-burning"
t "Receipt printer, burn it: it burns away" wait_for 20 events_have "receipt burned"
t "Receipt printer, burn it: nothing left on the desktop (0 receipts)" wait_for 10 printer_is 1 0 1
t "Receipt printer, burn it: still running after the fire" app_running
t "Receipt printer, burn it: quits cleanly" stop_app
# The spike on the desktop: six done tickets (five, and the sample task already done), Done on the rail makes seven,
# and the lighter burns the stack.
rm -f "$EVENTS"
open -n "$DEST" --args --demo --demo-page today --demo-desk --demo-desk-view rail --demo-desk-only --demo-spike 5 --demo-finish
t "Desktop spike burn: the app starts" wait_for 30 app_running
t "Desktop spike burn: Done on the rail makes seven" wait_for 20 events_have "desk ticket spiked"
sleep 3
snap "desk-spike-burning"
t "Desktop spike burn: the lighter burns all seven" wait_for 20 events_have "spike burned 7"
t "Desktop spike burn: still running after the fire" app_running
t "Desktop spike burn: quits cleanly" stop_app
rm -f "$EVENTS"
open -n "$DEST" --args --demo --demo-page today --demo-printer --demo-desk --demo-desk-only --demo-desk-count 2 --demo-finish
t "Receipt printer + notes: the printer, and a spike for its receipts" wait_for 30 printer_is 1 0 1
t "Receipt printer + notes: 6 notes" wait_for 10 desk_is 6 0 1
t "Receipt printer + notes: Done burns a note" wait_for 20 events_have "desk note burned"
t "Receipt printer + notes: the task you finished prints on the receipt by itself" wait_for 10 events_have "receipt task printed"
eq "Receipt printer + notes: it prints once" "$(events_count "receipt task printed")" "1"
sleep 2
snap "printer-task-printed"
t "Receipt printer + notes: quits cleanly" stop_app
open -n "$DEST" --args --demo --demo-page today --demo-printer --demo-receipt --demo-desk-only --demo-appearance dark
t "Receipt printer in Dark Mode: the printer appears" wait_for 30 printer_is 1 0 1
sleep 3
snap "printer-dark"
t "Receipt printer in Dark Mode: quits cleanly" stop_app
eq "No crash reports while opening every screen" "$(crash_reports)" "$before_crashes"
[ "$(crash_reports)" != "$before_crashes" ] && python3 "$(dirname "$0")/crashdump.py" | tee -a "$REPORT"
eq "Sample data never touches your real data folder" \
   "$(ls -A "$HOME/Library/Application Support/Listy" 2>/dev/null | sort | tr '\n' ' ')" "$data_before"
if [ -d "$HOME/Library/Application Support/Listy" ]; then
    eq "Your data folder is private to you (700)" "$(stat -f '%Lp' "$HOME/Library/Application Support/Listy")" "700"
fi
rm -rf "$DEST" "$HOME/Library/Application Support/Listy"
defaults delete "$BUNDLE_ID" >/dev/null 2>&1 || true

# ---------------------------------------------------------------------------------------------------------
section "6. The one-file installer: install, update, remove"
export LISTY_QUIET=1 LISTY_ANSWER_SHORTCUTS="Dock and Desktop"
dock_tiles() { defaults read com.apple.dock persistent-apps 2>/dev/null | grep -c "Listy.app" || true; }
bash "$INSTALLER" > "$OUT/installer-1.txt" 2>&1
code=$?
show "$OUT/installer-1.txt"
eq "Installer finishes" "$code" "0"
t "Installer put the app in Applications" test -d "$DEST"
eq "Installed version" "$(plist "$DEST/Contents/Info.plist" CFBundleShortVersionString)" "$VERSION"
t "Installed app's signature is valid" codesign --verify --strict "$DEST"
eq "Desktop shortcut points at the app" "$(readlink "$HOME/Desktop/$APP_NAME")" "$DEST"
eq "One Dock icon added" "$(dock_tiles)" "1"
t "Disk image saved on the Desktop" test -f "$HOME/Desktop/$APP_NAME.dmg"
t "That disk image verifies" hdiutil verify "$HOME/Desktop/$APP_NAME.dmg"
t "Build log has no errors" sh -c "! grep -q 'error:' '$HOME/Library/Application Support/Listy/Installer/source/build-log.txt'"
t "Installer opened the app" wait_for 30 app_running
t "Installed app's window appears" wait_for 30 window_shown
snap "after-installer"
"$DEST/Contents/MacOS/Listy" --self-test > "$OUT/selftest-installed.txt" 2>&1
eq "Installed app passes its self-test" "$?" "0"
stop_app
LISTY_ANSWER_EXISTING=Update bash "$INSTALLER" > "$OUT/installer-2.txt" 2>&1
code=$?
show "$OUT/installer-2.txt"
eq "Running the installer again updates the app" "$code" "0"
eq "Update keeps one Dock icon" "$(dock_tiles)" "1"
t "App still in Applications after the update" test -d "$DEST"
stop_app
LISTY_ANSWER_REMOVE=Remove bash "Uninstall Listy.command" > "$OUT/uninstall.txt" 2>&1
code=$?
show "$OUT/uninstall.txt"
eq "Uninstaller finishes" "$code" "0"
t "Uninstaller removed the app" test ! -e "$DEST"
t "Uninstaller removed saved data" test ! -e "$HOME/Library/Application Support/Listy"
t "Uninstaller removed the Desktop shortcut" test ! -L "$HOME/Desktop/$APP_NAME"
# (The Dock starts again and takes a few seconds over its list.)
for _ in $(seq 1 30); do [ "$(dock_tiles)" = "0" ] && break; sleep 1; done
eq "Uninstaller removed the Dock icon" "$(dock_tiles)" "0"
eq "Still no crash reports" "$(crash_reports)" "$before_crashes"

# ---------------------------------------------------------------------------------------------------------
section "Summary"
log "$PASS passed, $FAIL failed on this Mac (plus $SELF_N self-test checks inside the app, run 3 times)"
[ "$FAIL" -eq 0 ]
