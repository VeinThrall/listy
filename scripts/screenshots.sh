#!/bin/bash
# Opens the app in demo mode (sample data, nothing of yours) on each page and takes a screenshot of the window.
# Each picture is also printed into the log as a small JPEG in base64, between SCREENSHOT-BEGIN/END lines.
#   ./scripts/screenshots.sh "build/Listy.app" [out-folder]
#   ONLY="today|desk-.*" takes just those; PART=2/3 takes the second third (so three Macs can share the work).
set -uo pipefail
APP="${1:?app}"
OUT="${2:-build/screens}"
mkdir -p "$OUT"
EXE="$APP/Contents/MacOS/Listy"
# (With Reduce Motion on, paper fades instead of flying or scrunching up, and with Reduce Transparency on, glass isn't clear.)
"$(dirname "$0")/usual-mac.sh"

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

# Every window on the screen, from front to back, and whether anyone could see them.
cat > "$OUT/stack.swift" <<'SWIFT'
import AppKit
for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [] {
    let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
    print("STACK", w[kCGWindowOwnerName as String] ?? "-", "layer", w[kCGWindowLayer as String] ?? "-", "alpha", w[kCGWindowAlpha as String] ?? "-",
          "at", b["X"] ?? 0, b["Y"] ?? 0, "size", b["Width"] ?? 0, b["Height"] ?? 0)
}
let session = CGSessionCopyCurrentDictionary() as? [String: Any] ?? [:]
print("STACK display asleep", CGDisplayIsAsleep(CGMainDisplayID()) != 0, "locked", session["CGSSessionScreenIsLocked"] ?? "no",
      "on console", session["kCGSSessionOnConsoleKey"] ?? "-", "in front", NSWorkspace.shared.frontmostApplication?.localizedName ?? "nothing")
SWIFT
swiftc -O "$OUT/stack.swift" -o "$OUT/stack" 2>&1 | grep "error" | head -5

# Puts the mouse somewhere on the screen, in points from its top left corner.
cat > "$OUT/point.swift" <<'SWIFT'
import CoreGraphics
let a = CommandLine.arguments
if a.count == 3, let x = Double(a[1]), let y = Double(a[2]) { CGWarpMouseCursorPosition(CGPoint(x: x, y: y)) }
SWIFT
swiftc -O "$OUT/point.swift" -o "$OUT/point" 2>&1 | grep "error" | head -5

# Listy keeps its window's size and place. Forgets them on GitHub's Macs, so no picture depends on the one before.
ID="$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$APP/Contents/Info.plist")"
fresh() { [ "${GITHUB_ACTIONS:-}" != "true" ] || defaults delete "$ID" >/dev/null 2>&1; }

COUNT=0
wanted() {
    [[ "$1" =~ ^(${ONLY:-.*})$ ]] || return 1
    COUNT=$((COUNT + 1))
    [ -z "${PART:-}" ] || [ $((COUNT % ${PART#*/})) -eq $((${PART%/*} % ${PART#*/})) ]
}

# How much of the processor Listy uses while nobody touches it. (REST=1 before a shot. It should be next to nothing.)
rest() {
    local pid before after; pid="$(pgrep -x Listy | head -1)"
    before="$(ps -o time= -p "$pid" | tr -d ' ')"; sleep 6; after="$(ps -o time= -p "$pid" | tr -d ' ')"
    echo "REST $1: $before of processor time, $after six seconds later"
}

shot() { # shot NAME [window|screen] args…   (NOWAIT=1: SHOT_WAIT counts from launch, not from the window appearing; BEHIND=2:
    # another app is in front for so many seconds by then, and macOS takes the color off its own switches)
    local name="$1" kind="$2"; shift 2
    wanted "$name" || return 0
    pkill -x Listy >/dev/null 2>&1; sleep 1; fresh
    open -n "$APP" --args --demo "$@"
    local id=0
    if [ -z "${NOWAIT:-}" ]; then
        for _ in $(seq 1 30); do id="$("$OUT/winid")"; [ "$id" != "0" ] && break; sleep 1; done
    fi
    sleep "${SHOT_WAIT:-4}"
    [ -z "${BEHIND:-}" ] || { open -a Finder; sleep "$BEHIND"; }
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
    [ -z "${REST:-}" ] || rest "$name"
    pkill -x Listy >/dev/null 2>&1
    echo "shot $name (window $id)"
}

# The same window again and again, smaller, to see how something moves. A picture that's the same as the one before is left out.
film() { # film NAME SECONDS args…   (SKIP=3: starts that long after the window appears; SIZE=900: how wide; POINT="x y": where the mouse is)
    local name="$1" long="$2" id=0 i=0 end was="" now; shift 2
    local -a taken; taken=()
    wanted "$name" || return 0
    pkill -x Listy >/dev/null 2>&1; sleep 1; fresh
    [ -z "${POINT:-}" ] || "$OUT/point" $POINT
    open -n "$APP" --args --demo "$@"
    for _ in $(seq 1 90); do id="$("$OUT/winid")"; [ "$id" != "0" ] && break; sleep 0.3; done
    sleep "${SKIP:-0}"; end=$((SECONDS + long))
    while [ $SECONDS -lt $end ]; do
        i=$((i + 1)); screencapture -x -o -l "$id" "$OUT/film.png"; now="$(md5 -q "$OUT/film.png")"
        [ "$now" = "$was" ] && continue
        was="$now"; now="$name-$(printf %03d $i)"; mv "$OUT/film.png" "$OUT/$now.png"; taken+=("$now")
    done
    # (How it ended, once as the window and once as the screen, and what lies in front of what.)
    screencapture -x -o -l "$id" "$OUT/$name-end.png"; screencapture -x "$OUT/$name-screen.png"; "$OUT/stack"
    pkill -x Listy >/dev/null 2>&1
    echo "film $name: $i pictures in $long seconds, ${#taken[@]} different"
    for now in "${taken[@]}"; do emit "$now" "${SIZE:-700}"; done
    emit "$name-end" 2440; emit "$name-screen" 1920
}

# Diagnostics for the first launch: process state, every window it owns, and what the main thread is doing.
cat > "$OUT/wins.swift" <<'SWIFT'
import CoreGraphics
import Foundation
let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
for w in list {
    let owner = w[kCGWindowOwnerName as String] as? String ?? ""
    guard owner.contains("Listy") else { continue }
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

for page in today orders calendar prep report connections; do
    shot "$page" window --demo-page "$page"
done
# The same pages in the smallest window there can be.
for page in today orders calendar prep report connections; do
    shot "narrow-$page" window --demo-page "$page" --demo-size 900x680
done
for page in today calendar prep report connections; do shot "$page-dark" window --demo-page "$page" --demo-appearance dark; done
shot "tasks-spike-dark" window --demo-page orders --demo-spike 5 --demo-appearance dark
# Today when there's nothing to show yet, and a symbol's name.
for day in setup reading trouble allow clear; do shot "today-$day" window --demo-page today --demo-today "$day"; done
shot "symbol-name" screen --demo-page today --demo-point "Settings"
# The Tasks page as a rail, notes, one list and both, the rail's two chef looks, and the one question about looks.
shot "tasks-notes" window --demo-page orders --demo-tasks-view notes
shot "tasks-list" window --demo-page orders --demo-tasks-view notes --demo-notes-style list
shot "tasks-both-list" window --demo-page orders --demo-tasks-view both --demo-notes-style list
shot "tasks-both" window --demo-page orders --demo-tasks-view both
shot "tasks-board" window --demo-page orders --demo-rail-look board
shot "tasks-whites" window --demo-page orders --demo-rail-look whites
shot "tasks-whites-dark" window --demo-page orders --demo-rail-look whites --demo-appearance dark
# The four rooms: the Tasks page, Today and the desktop in each; then in the dark, with seven done, and one opening.
REST=1 shot "room-none" window --demo-page orders --demo-rail-look kitchen --demo-spike 5
for room in cafe tiles pastry evening; do
    REST=1 shot "room-$room" window --demo-page orders --demo-rail-look "$room" --demo-spike 5
    shot "room-$room-today" window --demo-page today --demo-rail-look "$room"
    REST=1 shot "room-$room-desk" screen --demo-page today --demo-desk --demo-desk-view rail --demo-desk-only --demo-rails 2 --demo-rail-look "$room"
done
for room in cafe tiles pastry; do shot "room-$room-dark" window --demo-page orders --demo-rail-look "$room" --demo-spike 5 --demo-appearance dark; done
shot "room-tiles-today-dark" window --demo-page today --demo-rail-look tiles --demo-appearance dark
shot "room-tiles-report-dark" window --demo-page report --demo-rail-look tiles --demo-appearance dark
shot "room-cafe-calendar-dark" window --demo-page calendar --demo-rail-look cafe --demo-appearance dark
shot "room-pastry-prep-dark" window --demo-page prep --demo-rail-look pastry --demo-appearance dark
shot "room-cafe-black" window --demo-page orders --demo-rail-look cafe --demo-spike 5 --demo-appearance black
for room in cafe tiles pastry evening; do SHOT_WAIT=6.5 shot "room-$room-seven" window --demo-page orders --demo-rail-look "$room" --demo-serve 4 --demo-size 1220x960; done
shot "room-evening-black" window --demo-page orders --demo-rail-look evening --demo-appearance black --demo-spike 5
shot "room-cafe-calendar" window --demo-page calendar --demo-rail-look cafe
shot "room-tiles-calendar" window --demo-page calendar --demo-rail-look tiles
shot "room-tiles-big" window --demo-page calendar --demo-rail-look tiles --demo-size 1760x1000
shot "room-tiles-prep" window --demo-page prep --demo-rail-look tiles
# (Tasks as lined lists, in every room.)
for room in cafe tiles pastry evening; do shot "room-$room-list" window --demo-page orders --demo-tasks-view both --demo-notes-style list --demo-rail-look "$room"; done
shot "room-cafe-list-dark" window --demo-page orders --demo-tasks-view notes --demo-notes-style list --demo-rail-look cafe --demo-appearance dark
shot "room-evening-report" window --demo-page report --demo-rail-look evening
shot "room-cafe-connections" window --demo-page connections --demo-rail-look cafe
# (With another app in front you still see which week is picked, and between the calendar's days nothing sticks out.)
for room in cafe tiles pastry evening; do
    BEHIND=2 shot "room-$room-report-behind" window --demo-page report --demo-rail-look "$room"
    BEHIND=2 shot "room-$room-calendar-behind" window --demo-page calendar --demo-rail-look "$room"
done
BEHIND=2 shot "room-pastry-report-behind-dark" window --demo-page report --demo-rail-look pastry --demo-appearance dark
BEHIND=9 shot "room-cafe-calendar-behind-long" window --demo-page calendar --demo-rail-look cafe
BEHIND=3 shot "room-cafe-calendar-behind-screen" screen --demo-page calendar --demo-rail-look cafe
BEHIND=2 shot "calendar-behind" window --demo-page calendar
BEHIND=2 shot "calendar-behind-dark" window --demo-page calendar --demo-appearance dark
# (In the smallest window there can be; with the forms, a list and the timer over a page; and with nothing to show yet.)
for room in cafe tiles pastry evening; do
    for page in orders today calendar report; do shot "room-$room-$page-narrow" window --demo-page "$page" --demo-rail-look "$room" --demo-spike 5 --demo-size 900x680; done
done
for room in cafe evening; do
    SHOT_WAIT=6 shot "room-$room-new-task" screen --demo-page orders --demo-rail-look "$room" --demo-newtask --demo-more
    shot "room-$room-details" screen --demo-page orders --demo-rail-look "$room" --demo-details
    shot "room-$room-completed" screen --demo-page orders --demo-rail-look "$room" --demo-list completed
    shot "room-$room-cook" window --demo-page today --demo-rail-look "$room" --demo-cook
    for day in setup reading trouble allow clear; do shot "room-$room-today-$day" window --demo-page today --demo-rail-look "$room" --demo-today "$day"; done
done
SHOT_WAIT=5 shot "room-popover" screen --demo-page orders --demo-rail-look cafe --demo-look-popover
shot "room-settings" screen --demo-page today --demo-rail-look pastry --demo-settings look
SHOT_WAIT=5 shot "room-menu-bar" screen --demo-page today --demo-desk-only --demo-panel-sheet --demo-rail-look cafe
SHOT_WAIT=5 shot "room-peek" screen --demo-page today --demo-desk --demo-desk-view both --demo-desk-only --demo-rail-look evening --demo-peek
SHOT_WAIT=5 shot "room-peek-cafe" screen --demo-page today --demo-desk --demo-desk-view both --demo-desk-only --demo-rail-look cafe --demo-peek
SHOT_WAIT=5 shot "room-card" screen --demo-page today --demo-desk-only --demo-card-sheet --demo-rail-look tiles
# (Each room opening over another, slowly, from where the looks are picked. The window has to have settled first.)
for pair in cafe-tiles tiles-pastry pastry-evening evening-cafe; do
    SKIP=2 SIZE=900 POINT="1400 300" film "film-$pair" 18 --demo-page orders --demo-rail-look "${pair%-*}" --demo-spike 5 --demo-wait 4 --demo-open-room "${pair#*-}" --demo-slow 20
done
film "film-none" 8 --demo-page orders --demo-rail-look kitchen --demo-spike 5
film "film-cafe" 8 --demo-page orders --demo-rail-look cafe --demo-spike 5
film "film-evening" 8 --demo-page orders --demo-rail-look evening --demo-spike 5
SHOT_WAIT=5 shot "look-question" screen --demo-page orders --demo-look-picker
SHOT_WAIT=5 shot "look-popover" screen --demo-page orders --demo-look-popover
# Done pressed three times on the Tasks page fills the spike to seven: the lighter must come and burn it.
SHOT_WAIT=2.3 shot "spike-serve-full" window --demo-page orders --demo-serve 3
SHOT_WAIT=4.6 shot "spike-serve-burning" window --demo-page orders --demo-serve 3
SHOT_WAIT=8.5 shot "spike-serve-after" window --demo-page orders --demo-serve 3
# Your tasks on the desktop: sticky notes, the rail, rail + notes, and writing on each.
R="--demo-page today --demo-desk --demo-desk-view rail --demo-desk-only"
B="--demo-page today --demo-desk --demo-desk-view both --demo-desk-only"
shot "desk-sticky" screen --demo-page today --demo-desk --demo-desk-only
shot "desk-list" screen --demo-page today --demo-desk --demo-desk-only --demo-notes-style list
shot "desk-both-list" screen $B --demo-notes-style list
SHOT_WAIT=4 shot "desk-list-writing" screen --demo-page today --demo-desk --demo-desk-only --demo-notes-style list --demo-write
shot "desk-rail" screen $R
shot "desk-both" screen $B
shot "desk-both-dark" screen $B --demo-appearance dark
SHOT_WAIT=4 shot "desk-note-writing" screen --demo-page today --demo-desk --demo-desk-only --demo-write
SHOT_WAIT=4 shot "desk-rail-writing" screen $R --demo-write
# Both ends of the desktop rail pulled out to the edges of the screen; and two rails, one under the other, in each look.
SHOT_WAIT=5 shot "desk-rail-long" screen $R --demo-stretch-rail
for look in kitchen board whites; do shot "desk-rails-$look" screen $R --demo-rails 2 --demo-rail-look "$look"; done
# Done, in slow motion: a note burns, and a ticket is on its way to the spike. Then the desktop after each.
SHOT_WAIT=3 shot "desk-note-burning" screen --demo-page today --demo-desk --demo-desk-only --demo-finish --demo-slow 3
SHOT_WAIT=4.5 shot "desk-note-done" screen --demo-page today --demo-desk --demo-desk-only --demo-finish
SHOT_WAIT=2.6 shot "desk-ticket-flying" screen $R --demo-finish --demo-slow 6
SHOT_WAIT=4.5 shot "desk-ticket-spiked" screen $R --demo-finish
# Without opening Listy: the paper tab at the screen's edge, everything in front with the shortcut, and typing a task there.
shot "peek-tab" screen --demo-page today --demo-desk-only --demo-peek-tab
SHOT_WAIT=5 shot "peek" screen $B --demo-peek
SHOT_WAIT=5 shot "peek-dark" screen $B --demo-peek --demo-appearance dark
SHOT_WAIT=5 shot "peek-typing" screen $B --demo-peek-text "Quiz 3 FDNACCT fri 3pm"
# One task on a card of its own: with steps, your own, with the timer on it; and every kind of card side by side.
for card in quiz mine timer; do SHOT_WAIT=5 shot "card-$card" screen --demo-page today --demo-desk-only --demo-card "$card"; done
SHOT_WAIT=5 shot "card-sheet" screen --demo-page today --demo-desk-only --demo-card-sheet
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
# Burning, drawn by the app itself at fixed moments: a ticket, a spike slip, a note, a receipt.
shot "burn-sheet" screen --demo-page today --demo-desk-only --demo-burn-sheet
shot "burn-pile" screen --demo-page today --demo-desk-only --demo-burn-pile
# Paper being carried: every pose inside its window's outline, and the tape at each stage of coming off with the note.
shot "paper-sheet" screen --demo-page today --demo-desk-only --demo-paper-sheet
# Paper being scrunched up, stage by stage; and the menu bar's icon and panel, in Light and Dark Mode.
shot "crumple-sheet" screen --demo-page today --demo-desk-only --demo-crumple-sheet
SHOT_WAIT=5 shot "menu-bar" screen --demo-page today --demo-desk-only --demo-panel-sheet
# (Paper on the move is checked on a real Mac with the Demo menu, where each motion starts on command.)
SHOT_WAIT=3 shot "today-note-burning" window --demo-page today --demo-finish --demo-slow 3
shot "today-up" window --demo-page today --demo-school up
# The first run: signing in with an invite, then the three setup screens.
shot "sign-in" window --demo-page today --demo-sign-in tester
shot "onboarding" screen --demo-page today --demo-onboarding
shot "onboarding-look" screen --demo-page today --demo-onboarding look
# (The page with the most to pick from.)
shot "onboarding-both" screen --demo-page today --demo-onboarding look --demo-tasks-view both --demo-rail-look cafe
# (A room picked there: the setup is in its colors, and still at the same step.)
SHOT_WAIT=6 shot "onboarding-room" screen --demo-page today --demo-onboarding look --demo-open-room pastry
shot "onboarding-dark" screen --demo-page today --demo-onboarding look --demo-appearance dark
shot "onboarding-ready" screen --demo-page today --demo-onboarding ready
for room in cafe tiles pastry evening; do shot "onboarding-ready-$room" screen --demo-page today --demo-onboarding ready --demo-rail-look "$room"; done
shot "onboarding-connect-pastry" screen --demo-page today --demo-onboarding connect --demo-rail-look pastry
# A normal first launch, without sample data: one window, in front, with the setup in it. (Only on GitHub's Macs. On yours
# it would be your own Listy.)
if [ "${GITHUB_ACTIONS:-}" = "true" ] && wanted "first-launch"; then
    pkill -x Listy >/dev/null 2>&1; sleep 1; fresh
    open -n "$APP"; sleep 8
    "$OUT/stack" | grep -E " Listy |in front"
    screencapture -x "$OUT/first-launch.png"; emit "first-launch" 1400
    pkill -x Listy >/dev/null 2>&1
fi
shot "new-task" screen --demo-page orders --demo-newtask
SHOT_WAIT=6 shot "new-task-more" screen --demo-page orders --demo-newtask --demo-more
shot "cook" window --demo-page today --demo-cook
for tab in general look notifications stations privacy; do
    shot "settings-$tab" screen --demo-page today --demo-settings "$tab"
done
shot "settings-dark" screen --demo-page today --demo-settings look --demo-appearance dark
shot "details" screen --demo-page orders --demo-details
shot "list-completed" screen --demo-page orders --demo-list completed
shot "list-missing" screen --demo-page orders --demo-list missing
exit 0
