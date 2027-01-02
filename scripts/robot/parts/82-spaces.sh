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
killall TextEdit; sleep 4
shot spaces-full-left; same "after full screen"; works "after full screen" "Quiz 4: Ratio Analysis"

# (Opening Mission Control by its name does nothing on these Macs. This is what its key sends to the Dock.)
cat > "$WORK/expose.c" <<'C'
#include <CoreFoundation/CoreFoundation.h>
extern void CoreDockSendNotification(CFStringRef, int);
int main(int n, char **a) { CoreDockSendNotification(n > 1 ? CFSTR("com.apple.showdesktop.awake") : CFSTR("com.apple.expose.awake"), 0); return 0; }
C
clang -framework ApplicationServices "$WORK/expose.c" -o "$WORK/expose" 2>&1 | grep error
"$WORK/expose"; sleep 2.5; shot spaces-mission
hand --app Dock find "~add desktop" > /dev/null 2>&1 || { hand key ctrl+up; sleep 2.5; shot spaces-mission-key; }
hand --app Dock tree | head -40
hand hoverat 960 12; sleep 1.5; hand --app Dock press "~add desktop"; sleep 1.5; shot spaces-added
hand --app Dock tree | head -40
hand --app Dock press "~Desktop 2" || hand key esc; sleep 3
shot spaces-second
for w in "${all[@]}"; do try U6 "on the second desktop “${w}” is there too" up "$w"; done
# (Mission Control can still be up: a click on the empty desktop puts it away, and would be lost on a ✓.)
hand clickat 1000 1040; sleep 2
same "on the second desktop"; works "on the second desktop" "Data Privacy Notice form"
"$WORK/expose"; sleep 2.5; hand --app Dock press "~Desktop 1" || hand key esc; sleep 3
same "back on the first"
"$WORK/expose" aside; sleep 2.5; shot spaces-aside
"$WORK/expose" aside; sleep 2.5
same "after Show Desktop"
try U4 "Listy keeps running" alive
