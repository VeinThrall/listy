# (For finding out only.) What SwiftUI was drawing when RenderBox was needed on macOS 15.
REPORTS="$HOME/Library/Logs/DiagnosticReports"
with_tree() { # ARGS: Listy, and every drawing written down
    quit; : > "$EVENTS"; : > "$WORK/tree.txt"
    open -n --env SWIFTUI_PRINT_TREE=1 --stdout "$WORK/tree.txt" --stderr "$WORK/err.txt" "$APP" --args -ApplePersistenceIgnoreState YES --demo "$@"
    for _ in $(seq 1 40); do PID="$(pgrep -n -x Listy)" && break; sleep 0.25; done; sleep 4.5
}
cat > "$WORK/last.py" <<'P'
import re, sys
raw = open(sys.argv[1], errors="replace").read()
# Each drawing starts with a line at the very left.
trees, now = [], []
for l in raw.split("\n"):
    if l and not l[0].isspace() and not l.startswith(")"):
        if now: trees.append(now)
        now = [l]
    else: now.append(l)
if now: trees.append(now)
print(len(trees), "drawings,", len(raw), "bytes")
want = re.compile(r'text "|filter|blur|mask|blend|compositing|projection|rotation|transition|platform|opacity|image|drawing|interpol|state|archive|animation|symbol|geometry|clip|view')
for t in trees[-int(sys.argv[2]):]:
    print("DRAWING", len(t), "lines:", t[0][:200])
    seen = 0
    for l in t[1:]:
        if want.search(l):
            print("   ", l.strip()[:150]); seen += 1
            if seen > 45: print("    ..."); break
P
verdict() { # NAME HOWMANY
    if alive 2>/dev/null; then echo "WHERE $1: fine"; else
        for _ in $(seq 1 25); do ls "$REPORTS"/Listy* > /dev/null 2>&1 && break; sleep 1; done; sleep 1
        echo "WHERE $1: STOPPED, $(python3 scripts/crashdump.py | grep -c RenderBox) lines of RenderBox"
    fi
    python3 "$WORK/last.py" "$WORK/tree.txt" "${2:-10}"
    rm -f "$REPORTS"/Listy*; PID=""
    pkill -x "Problem Reporter" 2>/dev/null; pkill -x UserNotificationCenter 2>/dev/null
}
with_tree --demo-page today; hand show "Sticky notes"; sleep 0.5
hand press --by "Task note: Email Ms. Reyes" --role button "Done"; sleep 3.5; verdict "board, little motion: a note is ticked" 8
./scripts/usual-mac.sh
with_tree --demo-page orders --demo-tasks-view rail --demo-rail-look kitchen --demo-spike 2
hand key cmd+n; sleep 1; hand type "Water the plants friday 3pm"; sleep 0.6; hand press --role button "Add"; sleep 1.4
hand press --by "~Business Case Analysis" --role button "Done"; sleep 2.6; verdict "tasks, kitchen: ticked after a new task" 6
with_tree --demo-page today --demo-desk --demo-desk-view rail --demo-desk-only --demo-rail-look kitchen --demo-spike 2
hand press --by "~Business Case Analysis" --role button "Done"; sleep 3; verdict "desktop, kitchen: ticked" 12
try X1 "done" true
