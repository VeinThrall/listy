# Clicks on the desktop's paper reach Listy, wherever you click and without pointing there first: none falls through to what's
# behind. (macOS gives a see-through window only the clicks where it has something. A picture that can't be clicked is nothing.)
. "$HERE/desk.sh"
r="Listy rail"
aside() { hand hoverat 960 1070; sleep 0.8; }
# whole LOOK WINDOW: all of its buttons and fields, and a map of it for the log.
whole() { try C1 "$1: every button and field of “${2}”" hand solid --in "$2"; hand map "$2" 14; }
for look in kitchen board whites cafe tiles pastry evening; do
    desk --demo-desk --demo-desk-view rail --demo-rail-look "$look" --demo-spike 3 --demo-printer
    aside
    try C1 "$look: every button of the rail" hand solid --in "$r"
    try C2 "$look: every ticket, all over" hand solid --in "$r" "~, due"
    [ "$look" = kitchen ] || [ "$look" = cafe ] && hand map "$r" 14
    for w in "Listy spike" "Listy receipt printer"; do try C1 "$look: ${w}" hand solid --in "$w"; done
    shot "clicks-$look"
done
# (The pen goes where you click, on bare paper too.)
for look in kitchen cafe; do
desk --demo-desk --demo-desk-view rail --demo-spike 0 --demo-rail-look "$look"
aside
read -r -a t <<< "$(hand find --in "$r" "~Business Case Analysis, due")"
try C3 "$look: a click on bare paper, straight away" hand clickat $((t[0] + t[2] / 2)) $((t[1] + t[3] - 22))
try C3 "$look: and you can write on it" event "ticket writing"
sleep 0.6; shot "clicks-$look-writing"; hand key esc; sleep 0.6
aside
# (The little flame of a started task can't be clicked itself: the paper under it is.)
try C3 "$look: a task is started" hand press --in "$r" --by "~Business Case Analysis, due" --role button "Start cooking"; sleep 0.8; aside
try C2 "$look: its ticket, all over" hand solid --in "$r" "~Business Case Analysis, due"
shot "clicks-$look-cooking"
try C3 "$look: a blank ticket" hand press --in "$r" --role button "New task"; sleep 1; aside
whole "$look, blank" "$r"
hand key esc; sleep 0.6
hand press --in "$r" --by "~Business Case Analysis, due" --role button "Done"
# (The slip drops in: on a slow Mac that takes a moment.)
there "Undo" 8 --in "Listy: Undo" > /dev/null; sleep 0.6
whole "$look" "Listy: Undo"
done

desk --demo-desk --demo-desk-view notes --demo-desk-count 2 --demo-printer
aside; shot clicks-notes
hand windows | grep -oE "Listy (note: |receipt printer).*" > "$WORK/papers.txt"
while read -r w; do whole notes "$w" < /dev/null; done < "$WORK/papers.txt"
desk --demo-desk --demo-desk-view notes --demo-notes-style list
aside; shot clicks-list
whole list "Listy list"

# What comes up in front of everything: the quick bar, and a task's card.
for look in kitchen cafe; do
start --demo-page today --demo-rail-look "$look"
hand key ctrl+alt+space; sleep 1.4; aside; shot "clicks-$look-quickbar"
whole "$look" "Listy quick bar"
hand type "midterm"; sleep 0.8; hand key down; sleep 0.4; hand key return; sleep 1.5; aside; shot "clicks-$look-card"
card="$(hand windows | grep -oE "Listy: .*" | head -1)"
try C1 "$look: a task's card is up (${card})" test -n "$card"
whole "$look" "$card"
hand key esc; sleep 0.5
done
