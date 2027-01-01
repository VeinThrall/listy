# (For finding out only.) What changed in SwiftUI's last drawings when RenderBox was needed on macOS 15.
REPORTS="$HOME/Library/Logs/DiagnosticReports"
with_tree() { # ARGS: Listy, and every drawing written down
    quit; : > "$EVENTS"; : > "$WORK/tree.txt"
    open -n --env SWIFTUI_PRINT_TREE=1 --stdout "$WORK/tree.txt" --stderr "$WORK/err.txt" "$APP" --args -ApplePersistenceIgnoreState YES --demo "$@"
    for _ in $(seq 1 40); do PID="$(pgrep -n -x Listy)" && break; sleep 0.25; done; sleep 4.5
}
cat > "$WORK/last.py" <<'P'
import difflib, re, sys
raw = open(sys.argv[1], errors="replace").read()
# Each drawing starts with "View 0x… at Time(seconds: …):".
parts = re.split(r"^View (0x[0-9a-f]+) at Time\(seconds: ([0-9.]+)\):\n", raw, flags=re.M)
trees = [(parts[i], float(parts[i + 1]), parts[i + 2]) for i in range(1, len(parts) - 2, 3)]
print(len(trees), "drawings of", len({v for v, _, _ in trees}), "windows")
def plain(t):
    t = re.sub(r" #:(identity|version) \d+", "", t); t = re.sub(r"\(content-seed \d+\)", "", t)
    return [l.rstrip()[:230] for l in t.split("\n") if l.strip()]
last = {}
for n, (v, at, t) in enumerate(trees): last.setdefault(v, []).append(n)
# The last drawings of all, each next to the one before it of the same window.
for n in range(max(0, len(trees) - int(sys.argv[2])), len(trees)):
    v, at, t = trees[n]; mine = [k for k in last[v] if k < n]
    print("DRAWING", n, v[-6:], at, len(t.split("\n")), "lines", "" if mine else "(the first one)")
    if not mine: new = plain(t)[:70]
    else: new = [l for l in difflib.unified_diff(plain(trees[mine[-1]][2]), plain(t), lineterm="", n=1) if not l.startswith(("---", "+++"))]
    for l in new[:int(sys.argv[3])]: print("   ", re.sub(r"^([+\- ]?)( *)", lambda m: m.group(1) + " " * (len(m.group(2)) // 4), l)[:200])
    if len(new) > int(sys.argv[3]): print("    …", len(new), "lines in all")
P
verdict() { # NAME HOWMANY LINES
    if alive 2>/dev/null; then echo "WHERE $1: fine"; else
        for _ in $(seq 1 25); do ls "$REPORTS"/Listy* > /dev/null 2>&1 && break; sleep 1; done; sleep 1
        echo "WHERE $1: STOPPED, $(python3 scripts/crashdump.py | grep -c RenderBox) lines of RenderBox"
    fi
    python3 "$WORK/last.py" "$WORK/tree.txt" "$2" "$3"
    rm -f "$REPORTS"/Listy*; PID=""
    pkill -x "Problem Reporter" 2>/dev/null; pkill -x UserNotificationCenter 2>/dev/null
}
./scripts/usual-mac.sh
with_tree --demo-page today --demo-onboarding look --demo-rail-look kitchen; sleep 1
hand press --role button "Next"; sleep 1.5; verdict "setup, kitchen: on to the last step" 4 150
with_tree --demo-page orders --demo-tasks-view rail --demo-rail-look kitchen --demo-spike 2
hand key cmd+n; sleep 1; hand type "Water the plants friday 3pm"; sleep 0.6; hand press --role button "Add"; sleep 1.4
hand press --by "~Business Case Analysis" --role button "Done"; sleep 2.6; verdict "tasks, kitchen: ticked after a new task" 3 150
with_tree --demo-page orders --demo-tasks-view rail --demo-rail-look cafe --demo-spike 2
hand key cmd+n; sleep 1; hand type "Water the plants friday 3pm"; sleep 0.6; hand press --role button "Add"; sleep 1.4
hand press --by "~Business Case Analysis" --role button "Done"; sleep 2.6; verdict "tasks, cafe: ticked after a new task" 3 150
try X1 "done" true
