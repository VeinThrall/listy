#!/bin/bash
# Opens the app straight onto each of its pages, the way it opens after you quit it there, and checks that its window
# appears and that it stays open. Sample data only. (While a window opens, macOS asks everything in it where it is.
# macOS 27 stops an app that answers with something that isn't a number, and that can't happen on a page you go to later.)
#   ./scripts/open-every-page.sh "build/Listy.app"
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
print(list.filter { w in
    guard (w[kCGWindowOwnerPID as String] as? Int) == pid, (w[kCGWindowLayer as String] as? Int) == 0,
          let b = w[kCGWindowBounds as String] as? [String: Any],
          let width = b["Width"] as? Double, let height = b["Height"] as? Double else { return false }
    return width >= 600 && height >= 400
}.count)
SWIFT
swiftc -O "$WORK/windows.swift" -o "$WORK/windows" || exit 1
bad=0
look() { # look args…
    # (Without the question macOS asks after a crash: it would wait for an answer, and no window would open.)
    open -n -g "$APP" --args -ApplePersistenceIgnoreState YES --demo "$@"
    sleep "${LOOK_WAIT:-3}"
    local pid; pid="$(pgrep -nf "$APP/Contents/MacOS/Listy")"
    local n=0; [ -n "$pid" ] && n="$("$WORK/windows" "$pid")"
    if [ -z "$pid" ]; then echo "QUITS on: $*"; bad=$((bad + 1))
    elif [ "$n" -lt 1 ]; then echo "NO WINDOW on: $*"; bad=$((bad + 1))
    else echo "opens on: $*"; fi
    [ -n "$pid" ] && kill "$pid"
    sleep 0.7
}
for page in today orders calendar prep notes report connections; do look --demo-page "$page"; done
look --demo-page orders --demo-tasks-view notes
look --demo-page orders --demo-tasks-view both
look --demo-page today --demo-look ticket
look --demo-page today --demo-cook
look --demo-page orders --demo-details
look --demo-page orders --demo-newtask
look --demo-page today --demo-sign-in tester
look --demo-page today --demo-sign-in admin
look --demo-page today --demo-onboarding
look --demo-page today --demo-settings general
look --demo-page orders --demo-desk --demo-desk-view both --demo-printer --demo-receipt
echo "$bad failed"
[ "$bad" -eq 0 ]
