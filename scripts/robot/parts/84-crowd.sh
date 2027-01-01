# A whole year of tasks on the desktop: all of them as notes, as a list, and on the rail. It has to answer, and every note shows.
. "$HERE/desk.sh"
took() { local a b; a="$(python3 -c 'import time; print(int(time.time() * 1000))')"; "$@" > /dev/null; b="$(python3 -c 'import time; print(int(time.time() * 1000))')"; echo $((b - a)); }
desk --demo-year --demo-desk --demo-desk-view notes --demo-desk-count 0 --demo-printer
try U8 "all the notes come up" pile 118
sleep 4; shot crowd-notes
many="$(papers "Listy note:")"; say "  ($many notes)"
try U8 "none exactly on another" is "$(hand windows | awk '/Listy note:/ { print $2, $3 }' | sort | uniq -d)" ""
try U8 "all of them within the screen's width" is "$(hand windows | awk '/Listy note:/ && ($2 + $4 / 2 < 0 || $2 + $4 / 2 > 1920 || $3 + 120 > 1080 || $3 + 120 < 0)')" ""
say "  asking it where something is takes $(took hand find "Drag the base to move the spike") ms"
top="$(hand windows | grep -oE "Listy note: .*" | head -1)"
try U8 "the one on top is done" hand click --in "$top" "Done"
try U8 "it burns" event "desk note burned"
try U8 "and is gone" away "$top"
try U8 "one list" on "Listy spike" "Drag the base to move the spike" "On your desktop" "Notes" "One list"
try U8 "the list is up" up "Listy list"
try U8 "and no note is left" away "~Listy note:"
sleep 1; shot crowd-list
try U8 "the rail" on "Listy spike" "Drag the base to move the spike" "On your desktop" "Rail"
try U8 "it's up" up "Listy rail"
sleep 1.5; shot crowd-rail
for i in $(seq 1 12); do hand click "More tickets" || break; sleep 0.3; done; sleep 1.5; shot crowd-rail-far
grep "rail: to" "$EVENTS" | tail -1
# The first box that's on the screen now. (Many have the same name there.)
at="$(hand names --in "Listy rail" --role button "Done" | sed -E 's/^[^0-9-]*(-?[0-9]+),(-?[0-9]+) ([0-9]+)x([0-9]+).*/\1 \2 \3 \4/' | awk '$1 > 330 && $1 < 1300 { print int($1 + $3 / 2), int($2 + $4 / 2); exit }')"
was="$(events "desk ticket spiked")"
# shellcheck disable=SC2086
try U8 "far along, a ticket is ticked (at $at)" hand clickat $at
sleep 3; try U8 "it's on the spike" test "$(events "desk ticket spiked")" -gt "$was"
shot crowd-rail-after
# Light and dark while it's all up.
for mode in true false; do
    osascript -e "tell application \"System Events\" to tell appearance preferences to set dark mode to $mode" 2>&1; sleep 2.5; shot "crowd-dark-$mode"
    try U8 "dark mode $mode: it's all still up" up "Listy rail"
done
try U8 "Listy keeps running" alive
