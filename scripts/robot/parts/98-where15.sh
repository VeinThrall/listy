# (For finding out only.) What in a ticket's way to the spike on the desktop needs RenderBox on macOS 15?
./scripts/usual-mac.sh
REPORTS="$HOME/Library/Logs/DiagnosticReports"
verdict() { # NAME [full]
    if alive 2>/dev/null; then echo "WHERE $1: fine"; return; fi
    for _ in $(seq 1 30); do ls "$REPORTS"/Listy* > /dev/null 2>&1 && break; sleep 1; done; sleep 1
    python3 scripts/crashdump.py > "$WORK/crash.txt"
    echo "WHERE $1: STOPPED, $(grep -c RenderBox "$WORK/crash.txt") lines of RenderBox"
    [ "${2:-}" = full ] && grep -E "RenderBox|SwiftUI|Listy|AppKit|QuartzCore" "$WORK/crash.txt" | head -40
    rm -f "$REPORTS"/Listy*; PID=""
    pkill -x "Problem Reporter" 2>/dev/null; pkill -x UserNotificationCenter 2>/dev/null
}
desk() { start --demo-page today --demo-desk --demo-desk-view rail --demo-desk-only --demo-rail-look "$1" --demo-spike 2 "${@:2}"; sleep 1.5; }
press() { hand press --by "~Business Case Analysis" --role button "Done"; }
desk kitchen; press; sleep 2.6; verdict "desktop, kitchen" full
# Six times as slow: in which moment does it stop?
desk kitchen --demo-slow 6; press
for i in $(seq 1 24); do alive 2>/dev/null || { echo "WHERE slow: stopped before $i"; break; }; shot "slow-$i" 700; sleep 0.35; done
verdict "desktop, kitchen, slowly" full
grep -E "desk|spik|rail" "$EVENTS" | tail -5
# What SwiftUI was drawing at the end.
quit; : > "$EVENTS"
open -n --env SWIFTUI_PRINT_TREE=1 --stdout "$WORK/tree.txt" --stderr "$WORK/err.txt" "$APP" --args -ApplePersistenceIgnoreState YES --demo --demo-page today --demo-desk --demo-desk-view rail --demo-desk-only --demo-rail-look kitchen --demo-spike 2
for _ in $(seq 1 40); do PID="$(pgrep -n -x Listy)" && break; sleep 0.25; done; sleep 5
wc -c "$WORK/tree.txt" "$WORK/err.txt"; press; sleep 3; verdict "desktop, kitchen, with the tree"
wc -c "$WORK/tree.txt" "$WORK/err.txt"
echo "TREE-BEGIN"; tail -c 60000 "$WORK/tree.txt" | cut -c1-220 | tail -700; echo "TREE-END"
tail -c 3000 "$WORK/err.txt" | cut -c1-300
try X1 "done" true
