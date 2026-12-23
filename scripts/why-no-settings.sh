#!/bin/bash
# Temporary: opens Settings each way it can be opened, with sample data, and says what's on the screen and what the main
# thread is doing (only for GitHub's Macs).
[ -n "${GITHUB_ACTIONS:-}" ] || { echo "Only for GitHub's Macs."; exit 1; }
APP="$(cd "${1:?app}" && pwd)"
W="$(mktemp -d)"
cat > "$W/wins.swift" <<'SWIFT'
import CoreGraphics
import Foundation
let pid = Int(CommandLine.arguments[1])!
let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
for w in list where (w[kCGWindowOwnerPID as String] as? Int) == pid {
    let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
    print("  window layer", w[kCGWindowLayer as String] ?? "-", "onscreen", w[kCGWindowIsOnscreen as String] ?? 0, b["Width"] ?? 0, "x", b["Height"] ?? 0)
}
SWIFT
swiftc -O "$W/wins.swift" -o "$W/wins"
EVENTS="$(python3 -c 'import tempfile; print(tempfile.gettempdir())')/listy-demo-events.log"
what() { # The innermost calls of the main thread, without the indentation.
    sample "$1" 1 -mayDie -file "$W/s.txt" >/dev/null 2>&1
    awk '/main-thread/ {on = 1; next} on && /Thread_/ {exit} on' "$W/s.txt" | sed -E 's/^[ +!:|]*[0-9]+ //' | cut -c1-180 | tail -"${2:-25}"
}
look() {
    echo "=== $*"
    rm -f "$EVENTS"
    open -n "$APP" --args -ApplePersistenceIgnoreState YES --demo --demo-page today "$@"
    sleep "${WAIT:-14}"
    cat "$EVENTS"
    kill "$(pgrep -nx Listy)"; sleep 1
}
for round in 1 2; do
    look --demo-settings general --demo-old
    look --demo-settings general
    look --demo-settings general --demo-settings-by app
done
WAIT=20 look --demo-settings privacy --demo-wait 6 --demo-old
exit 0
