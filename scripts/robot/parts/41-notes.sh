# Sticky notes on the desktop, one for each task.
. "$HERE/desk.sh"
desk --demo-desk --demo-desk-view notes --demo-desk-count 2
n="Listy note: Buy index cards"
from="$(win "$n")"
try 79 "a note is dragged" hand drag --in "$n" "Buy index cards" -420 330 1
try 79 "it was in the hand, whole" event "note carried whole"
sleep 1
try 79 "and stays where it's dropped" near "$(moved "$from" -420 330)" "$(win "$n")" 6
hand drag --in "$n" "Buy index cards" 40 -20 0.12; sleep 1
try 79 "thrown quickly, it still follows" near "$(moved "$from" -380 310)" "$(win "$n")" 8
shot notes-dragged
try 79 "nothing was cut off" is "$(events "cut off")" 0

e="Listy note: Email Ms. Reyes"
try 81 "a click starts writing" hand click --in "$e" "Email Ms. Reyes"
try 81 "it's ready" event "desk note writing"
sleep 0.5; hand key cmd+a; hand type "Email the dean"; hand key return; hand type "Before lunch"; sleep 0.4
shot notes-writing
bare
try 81 "a click elsewhere keeps the title" there "Email the dean"
try 81 "and the line under it" there "Before lunch"
j="$(hand windows | grep -o "Listy note: Reflection.*")"
try 81 "a note on a calendar task" hand click --in "$j" "~Reflection Journal"
sleep 0.6; hand type "Two pages"; hand key cmd+return; sleep 0.6
try 81 "is kept with ⌘↩" there "Two pages"
sleep 0.6; hand click --in "$j" "~Reflection Journal"; sleep 0.8; hand key cmd+a; hand type "Three pages"; hand key esc
try 81 "Esc puts the pen down" gone "~Keep it, or just click away" 3 --in "$j"
try 81 "and keeps it" there "Three pages"

for way in left right together; do
    desk --demo-desk --demo-desk-view notes --demo-desk-count 1 --demo-tape $way
    try 80 "with the tape “${way}”, a note comes along" hand drag --in "$n" "Buy index cards" -200 200 0.9
    try 80 "whole" event "note carried whole"
    sleep 0.8
done

desk --demo-desk --demo-desk-view notes --demo-desk-count 1
hand drag --in "$n" "Buy index cards" -300 250 0.8; sleep 1
at="$(win "$n")"
try 82 "a note is ticked" hand click --in "$n" "Done"
sleep 1.2; shot notes-burning
try 82 "it burns" event "desk note burned"
try 82 "and it's gone" away "$n"
try 82 "Undo is offered" hand press --in "Listy: Undo" --role button "~Undo"
try 82 "it's back" up "$n"
sleep 1
try 82 "in its place" near "$at" "$(win "$n")"

# Its menu, every choice.
w="Listy note: Print NSTP waiver"
m() { on "$w" "Print NSTP waiver" "$@"; }
hand hoverat 600 900
read -r -a p <<< "$(middle "$w" "Print NSTP waiver")"; hand rightat "${p[0]}" "${p[1]}"; sleep 0.8
hand tree | grep MenuItem | head -40; shot notes-menu; hand key esc; sleep 0.4
try 83 "Start cooking" m "Start cooking"
sleep 0.6; shot notes-cooking
try 83 "Stop cooking" m "Stop cooking"
try 83 "Color, Blue" m "Color" "Blue"
sleep 0.5; shot notes-blue
try 83 "Edit" m "Edit"
try 83 "it's ready to write on" event "desk note writing"
hand key cmd+return; sleep 0.5
try 83 "Due…" m "Due…"
sleep 1; shot notes-due
try 83 "a day is saved" hand press "Save"
sleep 1
try 83 "and it's on the note" there "~in " 3 --in "$w"
try 83 "Details" m "Details"
try 83 "its card opens" event "task card open"
sleep 0.8; shot notes-card; hand key esc
try 83 "and closes with Esc" event "task card closed"
have="$(papers "Listy note:")"
try 83 "New note" m "New note"
sleep 1.2
try 83 "one more" is "$(papers "Listy note:")" "$((have + 1))"
hand type "Return the book"; sleep 0.3; bare
try 83 "what's written on it is kept" there "Return the book"
try 83 "a new note left empty" m "New note"
sleep 1; bare
try 83 "goes away again" is "$(papers "Listy note:")" "$((have + 1))"
c="Listy note: Group call for FDNMANP"
try 83 "Hold until, the first day in it" on "$c" "Group call for FDNMANP" "Hold until" "~ · "
try 83 "it's put aside" away "$c"
try 83 "Delete" m "Delete"
try 83 "it's gone" away "$w"
try 83 "Undo" hand press --in "Listy: Undo" --role button "~Undo"
try 83 "it's back" up "$w"
j="$(hand windows | grep -o "Listy note: Reflection.*")"
try 83 "Not for me, on a calendar task" on "$j" "~Reflection Journal" "Not for me"
try 83 "it's gone" away "$j"
# A list is open in front of Listy's pages, and you ask for Details on a note beside the window: its card opens. (In the window
# they would only turn up once the list closes.)
start --demo-page today --demo-list completed --demo-desk --demo-desk-view notes --demo-desk-count 2
osascript -e 'tell application "System Events" to tell process "Listy" to set position of (first window whose subrole is "AXStandardWindow") to {0, 40}' > /dev/null
sleep 1; shot notes-list-open
try 83 "a list is open in the window" there "Close"
try 83 "Details on a note beside it" on "Listy note: Buy index cards" "Buy index cards" "Details"
try 83 "its card opens" event "task card open"
sleep 0.6; shot notes-card-list
hand key esc; sleep 0.8; hand key esc; sleep 0.8
# A day for a note, while the keyboard is somewhere else: Esc is for that.
for from in "Listy's window" "another app"; do
    if [ "$from" = "another app" ]; then osascript -e 'tell application "Finder" to activate' > /dev/null; else hand clickat 560 52; fi
    sleep 0.8
    try 83 "Due… on a note, from ${from}" on "Listy note: Buy index cards" "Buy index cards" "Due…"
    try 83 "its day is up" there "Save"
    sleep 0.6; hand key esc
    try 83 "Esc closes it" gone "Save" 3
done
# The keyboard is in the day, not in Listy's window, where the arrow keys turn the pages. And Return saves, also from macOS's little calendar.
hand clickat 560 52; sleep 0.6; page="$(hand tree | grep -m1 'Window/StandardWindow')"
due() { hand names --in "Listy note: Buy index cards" "~in |~day|~late|~week|~Anytime" | head -3 | tr '\n' ' '; }
echo "     (due now: $(due))"
on "Listy note: Buy index cards" "Buy index cards" "Due…"; there "Save"; sleep 0.8
say "     (the keyboard is in: $(hand focused))"
# (To the day, and one further. A month further is off your list, and off the desktop.)
hand key right; sleep 0.3; hand key up; sleep 0.5
try 83 "the arrow keys don't turn the pages behind it" is "$(hand tree | grep -m1 'Window/StandardWindow')" "$page"
shot notes-due-up; hand key return
try 83 "Return saves the day" gone "Save" 3
echo "     (due now: $(due))"; sleep 0.8; shot notes-due-saved
on "Listy note: Buy index cards" "Buy index cards" "Due…"; there "Save"; sleep 0.8
# (Nothing typed here: the click is on the year, and last year's note is off the desktop.)
hand click --role datetimearea "Due"; sleep 0.8; shot notes-due-calendar; hand key return
try 83 "after a click on the day, one Return saves too" gone "Save" 3
echo "     (due now: $(due))"
# And afterwards: with a page of TextEdit in front, a day is saved with Return, and you type on. Where does it go?
open -a TextEdit --args -ApplePersistenceIgnoreState YES; sleep 3
hand --app TextEdit key cmd+n; sleep 1.5; hand type "before "; sleep 0.5
try 83 "Due… on a note, from a page you're writing" on "Listy note: Buy index cards" "Buy index cards" "Due…"
try 83 "its day is up" there "Save"
sleep 0.6; hand key return
try 83 "Return saves it" gone "Save" 3
sleep 0.5; hand type "after"; sleep 0.8; shot notes-due-textedit
say "     (typed on without a click, the page says: $(hand --app TextEdit names --role textarea "~before" | head -2))"
pkill -x TextEdit
