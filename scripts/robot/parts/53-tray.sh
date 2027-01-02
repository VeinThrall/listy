# The symbols down the side: every page with a click, and with the arrow keys. Each has one name, and only the page you're on
# says it's picked.
tray() { hand tree | grep -A8 'Group .*“Pages”' | grep Button; }
picked() { tray | grep " ON " | sed 's/^[^“]*“//; s/[,”].*//'; }
title() { sleep 0.8; hand tree | grep -m1 'Window/StandardWindow'; }
for look in kitchen cafe; do
    start --demo-page today --demo-rail-look "$look"
    tray
    try tray "$look: every symbol has one name" is "$(tray | sed 's/^[^“]*“//; s/[,”].*//' | tr '\n' ' ')" "Today Tasks Calendar Exam Prep Report Beta 1 Connections Settings "
    for name in "Tasks" "Calendar" "Exam Prep" "Report" "Connections" "Today"; do
        hand click --role button "$name|~$name,"
        try tray "$look: a click opens $name" has "$(title)" "$name"
        try tray "$look: only $name is picked" is "$(picked)" "$name"
    done
    hand key down; hand key down
    try tray "$look: two times down is the Calendar" is "$(sleep 0.8; picked)" "Calendar"
    hand key up
    try tray "$look: once up is Tasks" is "$(sleep 0.8; picked)" "Tasks"
    shot "tray-$look"
done
