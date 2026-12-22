#!/bin/bash
# Opens the app in demo mode (sample data, nothing of yours) on each page and takes a screenshot of the window.
# Each picture is also printed into the log as a small JPEG in base64, between SCREENSHOT-BEGIN/END lines.
#   ./scripts/screenshots.sh "build/Listy.app" [out-folder]
set -uo pipefail
APP="${1:?app}"
OUT="${2:-build/screens}"
mkdir -p "$OUT"
EXE="$APP/Contents/MacOS/Listy"

cat > "$OUT/winid.swift" <<'SWIFT'
import CoreGraphics
import Foundation
// Prints the id of the app's biggest on-screen window (0 if none).
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
var best = (id: 0, area: 0.0)
for w in list {
    let owner = w[kCGWindowOwnerName as String] as? String ?? ""
    guard owner == "Listy" || owner == "Listy", (w[kCGWindowLayer as String] as? Int) == 0,
          let b = w[kCGWindowBounds as String] as? [String: Any],
          let width = b["Width"] as? Double, let height = b["Height"] as? Double else { continue }
    if width * height > best.area { best = (w[kCGWindowNumber as String] as? Int ?? 0, width * height) }
}
print(best.id)
SWIFT
swiftc -O "$OUT/winid.swift" -o "$OUT/winid" >/dev/null 2>&1

emit() {
    sips -Z "$2" -s format jpeg -s formatOptions 70 "$OUT/$1.png" --out "$OUT/$1.jpg" >/dev/null 2>&1 || return 0
    echo "SCREENSHOT-BEGIN $1"; base64 -b 120 -i "$OUT/$1.jpg"; echo "SCREENSHOT-END $1"
}

# A close-up of part of the screen (in points from the top left of the main screen), at full detail.
cat > "$OUT/crop.swift" <<'SWIFT'
import AppKit
import ImageIO
import UniformTypeIdentifiers
let a = CommandLine.arguments
guard a.count == 7, let x = Double(a[3]), let y = Double(a[4]), let w = Double(a[5]), let h = Double(a[6]),
      let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: a[1]) as CFURL, nil),
      let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { exit(1) }
let screenWidth: CGFloat = NSScreen.screens.first?.frame.width ?? CGFloat(img.width)
let scale: Double = Double(img.width) / Double(screenWidth)
let full = CGRect(x: 0, y: 0, width: CGFloat(img.width), height: CGFloat(img.height))
let rect = CGRect(x: CGFloat(x * scale), y: CGFloat(y * scale), width: CGFloat(w * scale), height: CGFloat(h * scale)).intersection(full)
guard let part = img.cropping(to: rect),
      let dst = CGImageDestinationCreateWithURL(URL(fileURLWithPath: a[2]) as CFURL, UTType.png.identifier as CFString, 1, nil) else { exit(1) }
CGImageDestinationAddImage(dst, part, nil)
exit(CGImageDestinationFinalize(dst) ? 0 : 1)
SWIFT
swiftc -O "$OUT/crop.swift" -o "$OUT/crop" 2>&1 | grep "error" | head -5

shot() { # shot NAME [window|screen] args…   (NOWAIT=1: SHOT_WAIT counts from launch, not from the window appearing)
    local name="$1" kind="$2"; shift 2
    pkill -x Listy >/dev/null 2>&1; sleep 1
    open -n "$APP" --args --demo "$@"
    local id=0
    if [ -z "${NOWAIT:-}" ]; then
        for _ in $(seq 1 30); do id="$("$OUT/winid")"; [ "$id" != "0" ] && break; sleep 1; done
    fi
    sleep "${SHOT_WAIT:-4}"
    if [ "$kind" = "window" ] && [ "$id" != "0" ]; then
        screencapture -x -o -l "$id" "$OUT/$name.png"
        emit "$name" 1400
    else
        screencapture -x "$OUT/$name.png"
        emit "$name" 1400
        # CROP="x y w h": also a close-up of that part of the screen.
        if [ -n "${CROP:-}" ] && [ -x "$OUT/crop" ] && "$OUT/crop" "$OUT/$name.png" "$OUT/$name-close.png" $CROP 2>/dev/null; then
            emit "$name-close" 1400
        fi
    fi
    pkill -x Listy >/dev/null 2>&1
    echo "shot $name (window $id)"
}

# Diagnostics for the first launch: process state, every window it owns, and what the main thread is doing.
cat > "$OUT/wins.swift" <<'SWIFT'
import CoreGraphics
import Foundation
let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
for w in list {
    let owner = w[kCGWindowOwnerName as String] as? String ?? ""
    guard owner.contains("Listy") || owner.contains("Animo") else { continue }
    print("window", w[kCGWindowNumber as String] ?? "-", "layer", w[kCGWindowLayer as String] ?? "-",
          "onscreen", w[kCGWindowIsOnscreen as String] ?? "-", "bounds", w[kCGWindowBounds as String] ?? "-", "name", w[kCGWindowName as String] ?? "-")
}
SWIFT
swiftc -O "$OUT/wins.swift" -o "$OUT/wins" >/dev/null 2>&1
diag() {
    open -n "$APP" --args --demo --demo-page today
    sleep 12
    local pid; pid="$(pgrep -x Listy | head -1)"
    echo "DIAG pid=$pid"; ps -o pid,%cpu,state,etime -p "$pid" 2>/dev/null | sed 's/^/DIAG /'
    "$OUT/wins" | sed 's/^/DIAG /'
    sample "$pid" 2 -mayDie 2>/dev/null | grep -A 45 "Thread_.*DispatchQueue_1\|com.apple.main-thread" | head -60 | sed 's/^/DIAG /'
    log show --last 1m --predicate 'process == "Listy"' --style compact 2>/dev/null | tail -25 | sed 's/^/DIAG /'
    pkill -x Listy; sleep 1
}
[ -n "${LISTY_DIAG:-}" ] && diag

for page in today orders calendar prep notes report connections; do
    shot "$page" window --demo-page "$page"
done
shot "today-dark" window --demo-page today --demo-appearance dark
shot "tasks-spike-dark" window --demo-page orders --demo-spike 5 --demo-appearance dark
# The Tasks page three ways, the first-visit question, and the course picker.
shot "tasks-notes" window --demo-page orders --demo-tasks-view notes
shot "tasks-both" window --demo-page orders --demo-tasks-view both
shot "tasks-ask-view" window --demo-page orders --demo-ask-view
SHOT_WAIT=5 shot "courses-ask" window --demo-page today --demo-ask-courses
shot "tasks-hide-course" window --demo-page orders --demo-hide-course FDNACCT
# Done pressed three times on the Tasks page fills the spike to seven: the lighter must come and burn it.
SHOT_WAIT=2.3 shot "spike-serve-full" window --demo-page orders --demo-serve 3
SHOT_WAIT=4.6 shot "spike-serve-burning" window --demo-page orders --demo-serve 3
SHOT_WAIT=8.5 shot "spike-serve-after" window --demo-page orders --demo-serve 3
# Your tasks on the desktop: sticky notes (both looks), the rail, rail + notes, Done on each, and the one-time question.
shot "desk-sticky" screen --demo-page today --demo-desk --demo-desk-only
shot "desk-rail" screen --demo-page today --demo-desk --demo-desk-view rail --demo-desk-only
shot "desk-both" screen --demo-page today --demo-desk --demo-desk-view both --demo-desk-only
# Both ends of the desktop rail pulled out to the edges of the screen.
SHOT_WAIT=5 shot "desk-rail-long" screen --demo-page today --demo-desk --demo-desk-view rail --demo-desk-only --demo-stretch-rail
shot "desk-both-dark" screen --demo-page today --demo-desk --demo-desk-view both --demo-desk-only --demo-appearance dark
SHOT_WAIT=4 shot "desk-note-writing" screen --demo-page today --demo-desk --demo-desk-only --demo-write
SHOT_WAIT=4 shot "desk-rail-writing" screen --demo-page today --demo-desk --demo-desk-view rail --demo-desk-only --demo-write
SHOT_WAIT=1.4 shot "desk-rail-burning" screen --demo-page today --demo-desk --demo-desk-view rail --demo-desk-only --demo-finish
SHOT_WAIT=4.5 shot "desk-sticky-done" screen --demo-page today --demo-desk --demo-desk-only --demo-finish
SHOT_WAIT=5 shot "desk-ask" window --demo-page today --demo-ask-desk
# The receipt printer: today's receipt, PRINT, torn off, onto the spike; a task you finish printing by itself.
P="--demo-page today --demo-printer --demo-receipt --demo-desk-only"
CROP="0 0 760 800" shot "printer" screen $P
CROP="0 0 760 800" SHOT_WAIT=5.2 shot "printer-printed" screen $P --demo-print
CROP="0 0 760 800" SHOT_WAIT=7.4 shot "printer-torn" screen $P --demo-print --demo-tear
NOWAIT=1 SHOT_WAIT=10.4 shot "printer-spiking" screen $P --demo-print --demo-tear --demo-spike-receipt
SHOT_WAIT=10 shot "printer-spiked" screen $P --demo-print --demo-tear --demo-spike-receipt
CROP="0 0 760 800" shot "printer-dark" screen $P --demo-appearance dark
shot "printer-with-notes" screen $P --demo-desk --demo-desk-view both
CROP="0 0 760 800" SHOT_WAIT=5 shot "printer-task" screen --demo-page today --demo-printer --demo-desk --demo-desk-only --demo-desk-count 2 --demo-finish
# Burning, drawn by the app itself at fixed moments (a ticket, a spike slip, a receipt), then caught live on the
# desktop: a receipt, a ticket on the rail and the stack on the spike (times counted from launch).
shot "burn-sheet" screen --demo-page today --demo-desk-only --demo-burn-sheet
# Paper being carried: every pose inside its window's outline and the tape at each stage of its peel, then live.
shot "paper-sheet" screen --demo-page today --demo-desk-only --demo-paper-sheet
# Paper being scrunched up, stage by stage; and the menu bar's icon and panel, in Light and Dark Mode.
shot "crumple-sheet" screen --demo-page today --demo-desk-only --demo-crumple-sheet
SHOT_WAIT=5 shot "menu-bar" screen --demo-page today --demo-desk-only --demo-panel-sheet
for w in 3.4 3.7 4.0 4.9 5.8; do
    NOWAIT=1 SHOT_WAIT=$w shot "carry-receipt-$w" screen $P --demo-carry-receipt
done
for w in 2.6 2.9 3.2 4.2 5.0; do
    NOWAIT=1 SHOT_WAIT=$w shot "carry-note-$w" screen --demo-page today --demo-desk --demo-desk-only --demo-desk-count 2 --demo-carry-note
done
# A note carried to the spike and let go, and one burned from its right-click menu.
for w in 5.8 6.4 7.0 7.3 7.6; do
    NOWAIT=1 SHOT_WAIT=$w shot "spike-note-$w" screen --demo-page today --demo-desk --demo-desk-only --demo-desk-count 2 --demo-spike-note
done
for w in 6.2 7.0 7.8; do
    NOWAIT=1 SHOT_WAIT=$w shot "burn-note-$w" screen --demo-page today --demo-desk --demo-desk-only --demo-desk-count 2 --demo-finish --demo-burn-note
done
for w in 10.7 11.3 11.9 12.5; do
    NOWAIT=1 CROP="220 60 640 760" SHOT_WAIT=$w shot "burn-receipt-$w" screen $P --demo-print --demo-tear --demo-burn-receipt
done
for w in 3.6 4.2 4.8 5.4; do
    NOWAIT=1 CROP="240 480 560 560" SHOT_WAIT=$w shot "burn-rail-$w" screen --demo-page today --demo-desk --demo-desk-view rail --demo-desk-only --demo-finish
done
for w in 5.4 6.1 6.8 7.5; do
    NOWAIT=1 CROP="1500 420 420 620" SHOT_WAIT=$w shot "burn-spike-$w" screen --demo-page today --demo-desk --demo-desk-only --demo-desk-count 2 --demo-spike 5 --demo-finish
done
shot "today-tickets" window --demo-page today --demo-look ticket
SHOT_WAIT=2.2 shot "today-ticket-burning" window --demo-page today --demo-look ticket --demo-finish
SHOT_WAIT=3.0 shot "today-ticket-burning-2" window --demo-page today --demo-look ticket --demo-finish
SHOT_WAIT=2.0 shot "today-sticky-crumple" window --demo-page today --demo-finish
shot "today-up" window --demo-page today --demo-school up
shot "desktop-notes" screen --demo-page notes --demo-notes
# The first run: signing in (a tester's invite, the admin's Touch ID), then the two setup screens.
shot "sign-in" window --demo-page today --demo-sign-in tester
shot "sign-in-admin" window --demo-page today --demo-sign-in admin
shot "onboarding" screen --demo-page today --demo-onboarding
shot "onboarding-2" screen --demo-page today --demo-onboarding choices
shot "notes-exams" window --demo-page notes --demo-note 1
shot "new-task" screen --demo-page orders --demo-newtask
shot "cook" window --demo-page today --demo-cook
shot "settings-general" screen --demo-page today --demo-settings general
shot "settings-desktop" screen --demo-page today --demo-settings desktop
shot "settings-reminders" screen --demo-page today --demo-settings notifications
shot "settings-stations" screen --demo-page today --demo-settings stations
shot "settings-advanced" screen --demo-page today --demo-settings advanced
shot "notes-finishes" screen --demo-page notes --demo-notes --demo-finishes
shot "settings-privacy" screen --demo-page today --demo-settings privacy
shot "details" screen --demo-page orders --demo-details
shot "list-completed" screen --demo-page orders --demo-list completed
shot "list-missing" screen --demo-page orders --demo-list missing
# Listy Admin, with sample testers and a throwaway key.
ADMIN="$(dirname "$APP")/Listy Admin.app"
if [ -d "$ADMIN" ]; then
    for look in locked open; do
        if [ "$look" = "locked" ]; then open -n "$ADMIN" --args --demo --demo-locked; else open -n "$ADMIN" --args --demo; fi
        sleep 5
        screencapture -x "$OUT/admin-$look.png"
        emit "admin-$look" 1400
        pkill -x ListyAdmin >/dev/null 2>&1; sleep 1
        echo "shot admin-$look"
    done
fi
exit 0
