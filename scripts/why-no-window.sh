#!/bin/bash
# Opens the app on the sign-in and as on a normal first start (only for GitHub's Macs), and says what its main thread is
# doing if no window comes up.
#   ./scripts/why-no-window.sh build/Listy.app
[ -n "${GITHUB_ACTIONS:-}" ] || { echo "Only for GitHub's Macs."; exit 1; }
APP="$(cd "${1:?app}" && pwd)"
W="$(mktemp -d)"
cat > "$W/wins.swift" <<'SWIFT'
import CoreGraphics
import Foundation
let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
for w in list where (w[kCGWindowOwnerName as String] as? String) == "Listy" {
    let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
    print("window layer", w[kCGWindowLayer as String] ?? "-", "onscreen", w[kCGWindowIsOnscreen as String] ?? 0, b["Width"] ?? 0, "x", b["Height"] ?? 0)
}
SWIFT
swiftc -O "$W/wins.swift" -o "$W/wins"
look() {
    echo "=== ${*:-normal start}"
    if [ $# -gt 0 ]; then open -n "$APP" --args -ApplePersistenceIgnoreState YES "$@"; else open -n "$APP"; fi
    sleep 7
    local pid; pid="$(pgrep -nx Listy)"
    [ -n "$pid" ] || { echo "it isn't running"; return; }
    ps -o pid,%cpu,state,etime -p "$pid"
    "$W/wins"
    sample "$pid" 1 -mayDie -file "$W/s.txt" >/dev/null 2>&1
    # The innermost calls of the main thread (what it's waiting for), without the indentation.
    awk '/main-thread/ {on = 1; next} on && /Thread_/ {exit} on' "$W/s.txt" | sed -E 's/^[ +!:|]*[0-9]+ //' | cut -c1-200 | tail -45
    pkill -x Listy; sleep 1
}
look --demo --demo-page today --demo-sign-in tester
look
