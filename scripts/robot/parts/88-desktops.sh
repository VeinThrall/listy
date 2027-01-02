# Several desktops, real ones: Mission Control opens on GitHub's Macs too, it only takes its time. The paper is on each of them.
. "$HERE/desk.sh"
n="Listy note: Buy index cards"; all=("$n" "Listy rail" "Listy spike" "Listy receipt printer")
same() { local w; for w in "${all[@]}"; do try U4 "$1: “${w}” is where it was" near "$(sed -n "s/^$w: //p" "$WORK/places.txt")" "$(win "$w")" 4; done; }
works() { local was; was="$(events "desk ticket spiked")"; hand click --in "Listy rail" --by "~$2, due" --role button "Done"; sleep 2.5; try U4 "$1: a tick counts" test "$(events "desk ticket spiked")" -gt "$was"; }
# spaces: how many desktops there are, and the number of the one you see (asked of macOS itself).
cat > "$WORK/spaces.m" <<'C'
#import <Foundation/Foundation.h>
#include <dlfcn.h>
int main(void) { @autoreleasepool {
    void *h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY);
    int (*me)(void) = dlsym(h, "SLSMainConnectionID"); CFArrayRef (*all)(int) = dlsym(h, "SLSCopyManagedDisplaySpaces");
    if (!me || !all) { printf("unknown\n"); return 1; }
    NSDictionary *d = [(__bridge_transfer NSArray *)all(me()) firstObject];
    NSArray *s = d[@"Spaces"]; NSUInteger at = 0;
    for (NSUInteger i = 0; i < s.count; i++) if ([s[i][@"ManagedSpaceID"] isEqual:d[@"Current Space"][@"ManagedSpaceID"]]) at = i + 1;
    printf("%lu %lu\n", (unsigned long)s.count, (unsigned long)at); } return 0; }
C
clang -fobjc-arc -framework Foundation "$WORK/spaces.m" -o "$WORK/spaces" 2>&1 | grep -E "error|ndefined"
cat > "$WORK/expose.c" <<'C'
#include <CoreFoundation/CoreFoundation.h>
extern void CoreDockSendNotification(CFStringRef, int);
int main(void) { CoreDockSendNotification(CFSTR("com.apple.expose.awake"), 0); return 0; }
C
clang -framework ApplicationServices "$WORK/expose.c" -o "$WORK/expose" 2>&1 | grep error
spaces() { "$WORK/spaces"; }
# until SECONDS COMMAND…: waits until it's so.
until_so() { local end=$((SECONDS + $1)); shift; while [ $SECONDS -lt $end ]; do "$@" > /dev/null 2>&1 && return 0; sleep 1; done; return 1; }
at() { [ "$(spaces)" = "$1" ]; }
desk --demo-desk --demo-desk-view both --demo-printer
hand drag --in "$n" "Buy index cards" -300 200 0.8; sleep 1
for w in "${all[@]}"; do echo "$w: $(win "$w")"; done | tee "$WORK/places.txt"
echo "desktops, and which one: $(spaces)"
plus() { hand --app Dock tree 2> /dev/null | grep -qi "add desktop"; }
# (Each way gets minutes, the Dock is that slow there: asked again sooner, it would only close what's just opening.)
mission() {
    local way
    for way in "hand key ctrl+up" "$WORK/expose"; do
        eval "$way"; until_so 150 plus && { echo "Mission Control is open, with: $way"; return 0; }
        echo "not open, with: $way"
    done; return 1
}
# go N: to that desktop, by clicking it in Mission Control. (The robot's ctrl+arrow does nothing on these Macs.)
go() { mission; hand hoverat 960 12; sleep 2; hand --app Dock press "~Desktop $1"; until_so 30 at "2 $1"; sleep 4; }
# (When it doesn't come, there's nothing to try: a click while it's half open goes to Mission Control, not to the paper.)
mission || { say "  (Mission Control doesn't open on this Mac now, so there's no second desktop to try)"; return 0; }
shot desktops-mission
hand --app Dock tree | head -30
hand hoverat 960 12; sleep 2; shot desktops-bar; hand --app Dock press "~add desktop"; sleep 3; shot desktops-added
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
go 1; at "2 1" || { say "  (Mission Control didn't come back to the first one)"; return 0; }
try U6 "back on the first" at "2 1"
shot desktops-first
same "back on the first"; works "back on the first" "Business Case Analysis"
go 2; try U6 "and on the second once more" at "2 2"; same "on the second once more"
try U4 "Listy keeps running" alive
