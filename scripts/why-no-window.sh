#!/bin/bash
# Opens Listy on the sign-in and as on a normal first start, and Listy Admin (only for GitHub's Macs). Fails if a window
# doesn't come up, and says what the main thread is doing.
#   ./scripts/why-no-window.sh build/Listy.app "build/Listy Admin.app"
[ -n "${GITHUB_ACTIONS:-}" ] || { echo "Only for GitHub's Macs."; exit 1; }
APP="$(cd "${1:?app}" && pwd)"
ADMIN="$(cd "${2:?admin app}" && pwd)"
W="$(mktemp -d)"
bad=0
cat > "$W/wins.swift" <<'SWIFT'
import CoreGraphics
import Foundation
let pid = Int(CommandLine.arguments[1])!
let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
var big = false
for w in list where (w[kCGWindowOwnerPID as String] as? Int) == pid {
    let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
    let on = (w[kCGWindowIsOnscreen as String] as? Int ?? 0) != 0
    print("window layer", w[kCGWindowLayer as String] ?? "-", "onscreen", on, b["Width"] ?? 0, "x", b["Height"] ?? 0)
    if on, (b["Width"] as? Double ?? 0) > 400, (b["Height"] as? Double ?? 0) > 300 { big = true }
}
exit(big ? 0 : 1)
SWIFT
swiftc -O "$W/wins.swift" -o "$W/wins"
look() {
    local app="$1" name="$2"; shift 2
    echo "=== $name ${*:-(normal start)}"
    if [ $# -gt 0 ]; then open -n "$app" --args -ApplePersistenceIgnoreState YES "$@"; else open -n "$app"; fi
    sleep 7
    local pid; pid="$(pgrep -nx "$name")"
    [ -n "$pid" ] || { echo "it isn't running"; bad=1; return; }
    if "$W/wins" "$pid"; then
        echo "OPENED"
    else
        echo "NO WINDOW"; bad=1
        ps -o pid,%cpu,state,etime -p "$pid"
        sample "$pid" 1 -mayDie -file "$W/s.txt" >/dev/null 2>&1
        # The innermost calls of the main thread (what it's waiting for), without the indentation.
        awk '/main-thread/ {on = 1; next} on && /Thread_/ {exit} on' "$W/s.txt" | sed -E 's/^[ +!:|]*[0-9]+ //' | cut -c1-200 | tail -45
    fi
    pkill -x "$name"; sleep 1
}
look "$APP" Listy --demo --demo-page today --demo-sign-in tester
look "$APP" Listy --demo --demo-page today --demo-sign-in admin
look "$APP" Listy
look "$ADMIN" ListyAdmin
exit $bad
