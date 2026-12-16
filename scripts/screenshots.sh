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

shot() { # shot NAME [window|screen] args…
    local name="$1" kind="$2"; shift 2
    pkill -x Listy >/dev/null 2>&1; sleep 1
    open -n "$APP" --args --demo "$@"
    local id=0
    for _ in $(seq 1 30); do id="$("$OUT/winid")"; [ "$id" != "0" ] && break; sleep 1; done
    sleep "${SHOT_WAIT:-4}"
    if [ "$kind" = "window" ] && [ "$id" != "0" ]; then
        screencapture -x -o -l "$id" "$OUT/$name.png"
        emit "$name" 1400
    else
        screencapture -x "$OUT/$name.png"
        emit "$name" 1400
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
# The spike filled up: the lighter slides in and burns the done tickets (two moments of it).
SHOT_WAIT=1.6 shot "tasks-burn-1" window --demo-page orders --demo-spike 6
SHOT_WAIT=2.8 shot "tasks-burn-2" window --demo-page orders --demo-spike 6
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
shot "desk-tickets" screen --demo-page today --demo-desk --demo-desk-only --demo-look ticket
shot "desk-rail" screen --demo-page today --demo-desk --demo-desk-view rail --demo-desk-only
shot "desk-both" screen --demo-page today --demo-desk --demo-desk-view both --demo-desk-only
shot "desk-both-tickets" screen --demo-page today --demo-desk --demo-desk-view both --demo-desk-only --demo-look ticket --demo-appearance dark
SHOT_WAIT=2.4 shot "desk-ticket-burning" screen --demo-page today --demo-desk --demo-desk-only --demo-look ticket --demo-finish
SHOT_WAIT=2.3 shot "desk-rail-burning" screen --demo-page today --demo-desk --demo-desk-view rail --demo-desk-only --demo-finish
SHOT_WAIT=4.5 shot "desk-sticky-done" screen --demo-page today --demo-desk --demo-desk-only --demo-finish
SHOT_WAIT=5 shot "desk-ask" window --demo-page today --demo-ask-desk
shot "today-tickets" window --demo-page today --demo-look ticket
SHOT_WAIT=2.2 shot "today-ticket-burning" window --demo-page today --demo-look ticket --demo-finish
SHOT_WAIT=3.0 shot "today-ticket-burning-2" window --demo-page today --demo-look ticket --demo-finish
SHOT_WAIT=2.0 shot "today-sticky-crumple" window --demo-page today --demo-finish
shot "today-up" window --demo-page today --demo-school up
shot "orders-up" window --demo-page orders --demo-school up
shot "today-up-dark" window --demo-page today --demo-school up --demo-appearance dark
shot "desktop-notes" screen --demo-page notes --demo-notes
shot "onboarding" screen --demo-page today --demo-onboarding
shot "notes-exams" window --demo-page notes --demo-note 1
shot "new-task" screen --demo-page orders --demo-newtask
shot "cook" window --demo-page today --demo-cook
shot "settings-general" screen --demo-page today --demo-settings general
shot "notes-finishes" screen --demo-page notes --demo-notes --demo-finishes
shot "settings-privacy" screen --demo-page today --demo-settings privacy
shot "details" screen --demo-page orders --demo-details
shot "list-completed" screen --demo-page orders --demo-list completed
shot "list-missing" screen --demo-page orders --demo-list missing
exit 0
