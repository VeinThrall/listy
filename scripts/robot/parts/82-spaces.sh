# The screen asleep and awake, an app over the full screen, several desktops, and everything pushed aside: the paper stays.
. "$HERE/desk.sh"
n="Listy note: Buy index cards"; all=("$n" "Listy rail" "Listy spike" "Listy receipt printer")
where() { for w in "${all[@]}"; do echo "$w: $(win "$w")"; done; }
same() { local w; for w in "${all[@]}"; do try U4 "$1: “${w}” is where it was" near "$(sed -n "s/^$w: //p" "$WORK/places.txt")" "$(win "$w")" 4; done; }
works() { local was; was="$(events "desk ticket spiked")"; hand click --in "Listy rail" --by "~$2, due" --role button "Done"; sleep 2.5; try U4 "$1: a tick counts" test "$(events "desk ticket spiked")" -gt "$was"; }
desk --demo-desk --demo-desk-view both --demo-printer
hand drag --in "$n" "Buy index cards" -300 200 0.8; sleep 1
where | tee "$WORK/places.txt"
pmset displaysleepnow; sleep 8; caffeinate -u -t 3; sleep 4
shot spaces-woken; same "the screen slept"; works "the screen slept" "Business Case Analysis"

echo "text" > "$WORK/some.txt"; open -a TextEdit "$WORK/some.txt"; sleep 4
hand key ctrl+cmd+f; sleep 4; shot spaces-full
hand windows | head -30
hand key ctrl+alt+space; sleep 1.5; shot spaces-full-peek
try U5 "over a full-screen app the quick bar comes" there "Quick bar"
try U5 "and the paper" up "$n"
hand key esc; sleep 1.5; shot spaces-full-after
hand key ctrl+cmd+f; sleep 4; hand --app TextEdit key cmd+q; killall TextEdit; sleep 2
shot spaces-full-left; same "after full screen"; works "after full screen" "Quiz 4: Ratio Analysis"

open -a "Mission Control"; sleep 2.5; shot spaces-mission
hand --app Dock tree | head -40
hand hoverat 960 12; sleep 1.5; hand --app Dock press "~add desktop"; sleep 1.5; shot spaces-added
hand --app Dock tree | head -40
hand --app Dock press "~Desktop 2" || hand key esc; sleep 3
shot spaces-second
for w in "${all[@]}"; do try U6 "on the second desktop “${w}” is there too" up "$w"; done
same "on the second desktop"; works "on the second desktop" "Data Privacy Notice form"
open -a "Mission Control"; sleep 2.5; hand --app Dock press "~Desktop 1" || hand key esc; sleep 3
same "back on the first"
open -a "Mission Control" --args 1; sleep 2.5; shot spaces-aside
open -a "Mission Control" --args 1; sleep 2.5
same "after Show Desktop"
try U4 "Listy keeps running" alive
