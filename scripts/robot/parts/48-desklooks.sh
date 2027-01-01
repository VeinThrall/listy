# The desktop's paper in each room, the way most people have it: with things moving (desk.sh sees to that).
. "$HERE/desk.sh"
r="Listy rail"
box() { hand find --in "$r" --by "~$1, due" --role button "Done" | awk '{ print int($1 + $3 / 2), int($2 + $4 / 2) }'; }
both() { hand clickat $1 && sleep 0.3 && hand clickat $2; }
for look in cafe tiles pastry evening; do
    desk --demo-desk --demo-desk-view rail --demo-rail-look "$look" --demo-spike 3
    one="$(box "Business Case Analysis")"; two="$(box "Quiz 4: Ratio Analysis")"
    # Two quickly, one after the other: the second is the one that was pointed at.
    try L1 "$look: two tickets ticked quickly" both "$one" "$two"
    sleep 0.5; shot "look-$look-flying"
    try L1 "$look: both are on the spike" there "~6 of 7 done tickets"
    sleep 3.5
    try L1 "$look: Business Case Analysis is gone" is "$(hand count --in "$r" "Business Case Analysis")" 0
    try L1 "$look: Quiz 4 is gone" is "$(hand count --in "$r" "Quiz 4: Ratio Analysis")" 0
    try L1 "$look: no other one is" hand find --in "$r" "Group call for FDNMANP"
    try L2 "$look: a blank ticket" hand click --in "$r" --role button "New task"
    sleep 0.8; hand type "Lab safety quiz tomorrow 9am"; sleep 0.4; shot "look-$look-blank"; hand key return; sleep 1.2
    try L2 "$look: it hangs on the rail" there "~Lab safety quiz"
    from="$(win "$r")"
    try L3 "$look: the rail is dragged" hand drag "Drag to move the rail" 60 -300 0.9; sleep 1
    # (Within 6: with motion on, a slow Mac lets go of the rail one picture behind the pointer, 5 points at this speed.)
    try L3 "$look: and stays" near "$(moved "$from" 60 -300)" "$(win "$r")" 6
    try L3 "$look: another rail" hand drag "Number of rails" 0 70 0.6; sleep 1.2; shot "look-$look-two"
    # The seventh one burns them all.
    try L4 "$look: the seventh" hand click --in "$r" --by "~Reflection Journal: Week 10, due" --role button "Done"
    try L4 "$look: they burn" event "spike burned"
    sleep 2
    try L4 "$look: none left" there "~0 of 7 done tickets"
    try L4 "$look: Listy keeps running" alive
done

# From one look to the next with the menu on the desktop, with rail and notes up, and the notes as one list.
desk --demo-desk --demo-desk-view both --demo-printer --demo-spike 2
w="Listy spike"
for look in "Corner café" "Green kitchen" "Pastry case" "Evening café" "Chef's board" "Kitchen"; do
    try L5 "$look, from the menu on the spike" on "$w" "Drag the base to move the spike" "On your desktop" "Rail look" "$look"
    sleep 1.5; shot "look-menu-$(echo "$look" | tr -dc 'A-Za-z')"
    try L5 "$look: Listy keeps running" alive
    try L5 "$look: everything is still up" up "$r"
done
menus
