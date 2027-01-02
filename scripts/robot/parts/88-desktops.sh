# Several desktops, real ones: Mission Control opens on GitHub's Macs too, it only takes its time. The paper is on each of them.
. "$HERE/desk.sh"
n="Listy note: Buy index cards"; all=("$n" "Listy rail" "Listy spike" "Listy receipt printer")
same() { local w; for w in "${all[@]}"; do try U4 "$1: “${w}” is where it was" near "$(sed -n "s/^$w: //p" "$WORK/places.txt")" "$(win "$w")" 4; done; }
works() { local was; was="$(events "desk ticket spiked")"; hand click --in "Listy rail" --by "~$2, due" --role button "Done"; sleep 2.5; try U4 "$1: a tick counts" test "$(events "desk ticket spiked")" -gt "$was"; }
# spaces: how many desktops there are, and the number of the one you see (asked of macOS itself).
cat > "$WORK/spaces.m" <<'C'
#import <Foundation/Foundation.h>
extern int CGSMainConnectionID(void);
extern CFArrayRef CGSCopyManagedDisplaySpaces(int);
int main(void) { @autoreleasepool {
    NSDictionary *d = [(__bridge_transfer NSArray *)CGSCopyManagedDisplaySpaces(CGSMainConnectionID()) firstObject];
    NSArray *s = d[@"Spaces"]; NSUInteger at = 0;
    for (NSUInteger i = 0; i < s.count; i++) if ([s[i][@"ManagedSpaceID"] isEqual:d[@"Current Space"][@"ManagedSpaceID"]]) at = i + 1;
    printf("%lu %lu\n", (unsigned long)s.count, (unsigned long)at); } return 0; }
C
clang -fobjc-arc -framework Foundation -F/System/Library/PrivateFrameworks -framework SkyLight "$WORK/spaces.m" -o "$WORK/spaces" 2>&1 | grep -E "error|ndefined"
spaces() { "$WORK/spaces"; }
# until SECONDS COMMAND…: waits until it's so.
until_so() { local i t="$1"; shift; for i in $(seq 1 "$t"); do "$@" > /dev/null 2>&1 && return 0; sleep 1; done; return 1; }
at() { [ "$(spaces)" = "$1" ]; }
desk --demo-desk --demo-desk-view both --demo-printer
hand drag --in "$n" "Buy index cards" -300 200 0.8; sleep 1
for w in "${all[@]}"; do echo "$w: $(win "$w")"; done | tee "$WORK/places.txt"
echo "desktops, and which one: $(spaces)"
hand key ctrl+up
until_so 40 hand --app Dock find "~add desktop" && echo "Mission Control is open"
shot desktops-mission
hand --app Dock tree | head -30
hand hoverat 960 12; sleep 2; hand --app Dock press "~add desktop"; sleep 3; shot desktops-added
echo "desktops, and which one: $(spaces)"
try U6 "there's a second desktop" at "2 1"
hand --app Dock press "~Desktop 2" || { hand key esc; sleep 3; hand key ctrl+right; }
until_so 20 at "2 2"; sleep 4
try U6 "and it's the one you see" at "2 2"
shot desktops-second
for w in "${all[@]}"; do try U6 "on the second desktop “${w}” is there too" up "$w"; done
same "on the second desktop"; works "on the second desktop" "Data Privacy Notice form"
# (Moved here, it's there on the first as well.)
hand drag --in "$n" "Buy index cards" 120 60 0.8; sleep 1.5
for w in "${all[@]}"; do echo "$w: $(win "$w")"; done | tee "$WORK/places.txt"
hand key ctrl+alt+space; try U5 "on the second desktop the quick bar comes" there "Quick bar"; try U6 "and macOS stays on that desktop" at "2 2"; hand key esc; sleep 1
for i in 1 2 3; do hand key ctrl+left; until_so 15 at "2 1"; sleep 2; hand key ctrl+right; until_so 15 at "2 2"; sleep 2; done
hand key ctrl+left; until_so 15 at "2 1"; sleep 3
try U6 "back on the first" at "2 1"
shot desktops-first
same "back on the first"; works "back on the first" "Business Case Analysis"
try U4 "Listy keeps running" alive
