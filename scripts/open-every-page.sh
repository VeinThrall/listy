#!/bin/bash
# Opens the app straight onto each of its pages, the way it opens after you quit it there, and checks that its window
# appears and that it stays open. Sample data only. (While a window opens, macOS asks everything in it where it is.
# macOS 27 stops an app that answers with something that isn't a number, and that can't happen on a page you go to later.)
#   ./scripts/open-every-page.sh "build/Listy.app"      ONLY="--demo-settings" looks at just those
set -uo pipefail
APP="$(cd "${1:?app}" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
# Counts the real windows of one process (not alerts, and not what's on the desktop), on any Space.
cat > "$WORK/windows.swift" <<'SWIFT'
import CoreGraphics
import Foundation
let pid = Int(CommandLine.arguments[1]) ?? 0
let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
// How wide a real window of that process is, or nothing for any other.
func wide(_ w: [String: Any]) -> Double? {
    guard (w[kCGWindowOwnerPID as String] as? Int) == pid, (w[kCGWindowLayer as String] as? Int) == 0,
          let b = w[kCGWindowBounds as String] as? [String: Any],
          let width = b["Width"] as? Double, let height = b["Height"] as? Double else { return nil }
    return width >= 600 && height >= 400 ? width : nil
}
if CommandLine.arguments.contains("front") {
    // The one in front, by its width. (On the screen they're listed from the front to the back.)
    let shown = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    print(Int(shown.compactMap(wide).first ?? 0))
} else {
    print(list.compactMap(wide).count)
}
SWIFT
swiftc -O "$WORK/windows.swift" -o "$WORK/windows" || exit 1
bad=0
look() { # look args…   (FRONT=640: the window in front has to be that wide, and stay there)
    [[ "$*" == *"${ONLY:-}"* ]] || return 0
    # (Without the question macOS asks after a crash: it would wait for an answer, and no window would open.)
    open -n -g "$APP" --args -ApplePersistenceIgnoreState YES --demo "$@"
    sleep "${LOOK_WAIT:-3}"
    local pid; pid="$(pgrep -nf "$APP/Contents/MacOS/Listy")"
    local n=0; [ -n "$pid" ] && n="$("$WORK/windows" "$pid")"
    local front=""
    if [ -n "$pid" ] && [ -n "${FRONT:-}" ]; then
        for _ in $(seq 1 15); do [ "$("$WORK/windows" "$pid" front)" = "$FRONT" ] && break; sleep 1; done
        sleep 1.5; front="$("$WORK/windows" "$pid" front)"
    fi
    if [ -z "$pid" ]; then echo "QUITS on: $*"; bad=$((bad + 1))
    elif [ "$n" -lt 1 ]; then echo "NO WINDOW on: $*"; bad=$((bad + 1))
    elif [ -n "$front" ] && [ "$front" != "$FRONT" ]; then echo "NOT IN FRONT on: $* (that window is $front wide)"; bad=$((bad + 1))
    else echo "opens on: $*"; fi
    [ -n "$pid" ] && kill "$pid"
    sleep 0.7
}
for page in today orders calendar prep report connections; do look --demo-page "$page"; done
look --demo-page orders --demo-tasks-view notes
look --demo-page orders --demo-tasks-view both
for view in notes both; do look --demo-page orders --demo-tasks-view "$view" --demo-notes-style list; done
for rail in board whites; do look --demo-page orders --demo-tasks-view both --demo-rail-look "$rail"; done
for day in setup reading trouble allow clear; do look --demo-page today --demo-today "$day"; done
look --demo-page today --demo-cook
look --demo-page orders --demo-details
look --demo-page orders --demo-newtask
look --demo-page orders --demo-newtask --demo-more
look --demo-page orders --demo-look-picker
look --demo-page orders --demo-look-popover
look --demo-page today --demo-sign-in tester
look --demo-page today --demo-onboarding
look --demo-page today --demo-onboarding ready
# (Settings is a window of its own, in front of the main one.)
for tab in general look notifications stations privacy; do FRONT=640 look --demo-page today --demo-settings "$tab"; done
look --demo-page orders --demo-desk --demo-desk-view both --demo-printer --demo-receipt
look --demo-page orders --demo-desk --demo-desk-view rail --demo-rails 2 --demo-rail-look whites
look --demo-page orders --demo-desk --demo-desk-view both --demo-peek
look --demo-page orders --demo-desk --demo-desk-view notes --demo-notes-style list
look --demo-page orders --demo-card quiz
echo "$bad failed"
[ "$bad" -eq 0 ]
