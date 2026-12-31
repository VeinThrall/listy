# Clicks on the desktop's paper reach Listy, wherever you click and without pointing there first: none falls through to what's
# behind. (macOS gives a see-through window only the clicks where it has something. A picture that can't be clicked is nothing.)
. "$HERE/desk.sh"
r="Listy rail"
aside() { hand hoverat 960 1070; sleep 0.8; }
# whole LOOK WINDOW: all of its buttons and fields, and a map of it for the log.
whole() { try C1 "$1: every button and field of “${2}”" hand solid --in "$2"; hand map "$2" 14; }
for look in kitchen board whites cafe tiles pastry evening; do
    desk --demo-desk --demo-desk-view rail --demo-rail-look "$look" --demo-spike 3
    aside
    try C1 "$look: every button of the rail" hand solid --in "$r"
    try C2 "$look: every ticket, all over" hand solid --in "$r" "~, due"
    [ "$look" = kitchen ] || [ "$look" = cafe ] && hand map "$r" 14
    try C1 "$look: the spike" hand solid --in "Listy spike"
    shot "clicks-$look"
done
# (The pen goes where you click, on bare paper too.)
desk --demo-desk --demo-desk-view rail --demo-spike 0
aside
read -r -a t <<< "$(hand find --in "$r" "~Business Case Analysis, due")"
try C3 "a click on bare paper, straight away" hand clickat $((t[0] + t[2] / 2)) $((t[1] + t[3] - 22))
try C3 "and you can write on it" event "ticket writing"
sleep 0.6; shot clicks-writing; hand map "$r" 14; hand key esc; sleep 0.6
aside
try C3 "a blank ticket" hand press --in "$r" --role button "New task"; sleep 1; aside
whole blank "$r"
hand key esc; sleep 0.6
hand press --in "$r" --by "~Business Case Analysis, due" --role button "Done"; sleep 1.2
whole undo "Listy: Undo"

desk --demo-desk --demo-desk-view notes --demo-desk-count 2 --demo-printer
aside; shot clicks-notes
hand windows | grep -oE "Listy (note: |receipt printer).*" > "$WORK/papers.txt"
while read -r w; do whole notes "$w" < /dev/null; done < "$WORK/papers.txt"
desk --demo-desk --demo-desk-view notes --demo-notes-style list
aside; shot clicks-list
whole list "Listy list"

# What comes up in front of everything: the quick bar, and a task's card.
start --demo-page today
hand key ctrl+alt+space; sleep 1.4; aside; shot clicks-quickbar
whole quick "Listy quick bar"
hand type "midterm"; sleep 0.8; hand key down; sleep 0.4; hand key return; sleep 1.5; aside; shot clicks-card
card="$(hand windows | grep -oE "Listy: .*" | head -1)"
try C1 "a task's card is up (${card})" test -n "$card"
whole card "$card"
hand key esc
