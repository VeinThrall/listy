# A trial, not a check: what closes a right-click menu of SwiftUI's while it's open.
quit
xcrun swiftc -O -o "$WORK/menus" scripts/robot/trial/menus.swift 2>&1 | grep -E 'error|warning: unre' | head -20
"$WORK/menus" & trial=$!
for _ in $(seq 1 150); do kill -0 $trial 2>/dev/null || break; sleep 1; done
kill $trial 2>/dev/null; wait $trial 2>/dev/null
try T1 "the trial ran" true
