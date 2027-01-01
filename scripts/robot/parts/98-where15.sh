# (For finding out only.) On macOS 15 on GitHub's Macs, Listy stops as soon as macOS's own drawing engine (RenderBox) is needed: a
# word or a symbol that's morphed, for one. Each case in a Listy of its own: which ones need it?
./scripts/usual-mac.sh
sw_vers | tail -2
REPORTS="$HOME/Library/Logs/DiagnosticReports"
verdict() { # NAME: did it stop?
    if alive 2>/dev/null; then echo "WHERE $1: fine"; return; fi
    for _ in $(seq 1 20); do ls "$REPORTS"/Listy* > /dev/null 2>&1 && break; sleep 1; done; sleep 1
    echo "WHERE $1: STOPPED, $(python3 scripts/crashdump.py | grep -cE 'RenderBox') lines of RenderBox"
    rm -f "$REPORTS"/Listy*; PID=""
    hand press --app "Problem Reporter" "Don't Send" 2>/dev/null; pkill -x "Problem Reporter" 2>/dev/null; pkill -x UserNotificationCenter 2>/dev/null
}
desk() { start --demo-page today --demo-desk --demo-desk-view rail --demo-desk-only --demo-rail-look "$1" --demo-spike 2 "${@:2}"; sleep 1.5; }
page() { start --demo-page orders --demo-tasks-view rail --demo-rail-look "$1" --demo-spike 2 "${@:2}"; }
tick() { hand press --by "~Business Case Analysis" --role button "Done"; sleep "${1:-2.6}"; }

for look in kitchen cafe evening; do
    desk $look; verdict "desktop rail, $look: open"
    desk $look; tick; verdict "desktop rail, $look: a ticket is ticked"
done
desk cafe; tick 0.2; verdict "desktop rail, cafe: right after the press"
desk cafe; tick 0.7; verdict "desktop rail, cafe: 0.7 s after the press"
desk cafe; hand hover "~Business Case Analysis"; sleep 1.5; verdict "desktop rail, cafe: the pointer on it"
for look in kitchen pastry; do
    start --demo-page today --demo-onboarding look --demo-rail-look $look; sleep 1
    hand press --role button "Next"; sleep 1.5; verdict "setup, $look: on to the last step"
done
page cafe; tick; verdict "tasks, cafe: ticked"
page cafe; hand click "~Business Case Analysis"; sleep 0.8; hand type "Seen"; sleep 0.3; hand key cmd+1; sleep 1.2; hand key cmd+2; sleep 1.4; verdict "tasks, cafe: a note written"
tick; verdict "tasks, cafe: and ticked with a note"
page cafe; hand press --by "~Business Case Analysis" --role button "Start cooking"; sleep 1; hand press "Stop cooking"; sleep 0.6; verdict "tasks, cafe: cooking and stopped"
tick; verdict "tasks, cafe: and ticked after that"
page cafe; hand key cmd+n; sleep 1; hand type "Water the plants friday 3pm"; sleep 0.6; hand press --role button "Add"; sleep 1.4; verdict "tasks, cafe: a new task"
tick; verdict "tasks, cafe: and ticked after that"
page cafe; hand key cmd+k; sleep 1; hand key esc; sleep 0.8; verdict "tasks, cafe: the timer's page and back"
tick; verdict "tasks, cafe: and ticked after the timer"
page kitchen; hand key cmd+n; sleep 1; hand type "Water the plants friday 3pm"; sleep 0.6; hand press --role button "Add"; sleep 1.4; tick; verdict "tasks, kitchen: ticked after a new task"
start --demo-page today; hand press "How your tasks look" 2>/dev/null; sleep 1; verdict "today: open"
try X1 "done" true
