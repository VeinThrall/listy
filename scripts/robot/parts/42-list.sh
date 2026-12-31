# Your sticky notes as one list on the desktop.
. "$HERE/desk.sh"
l="Listy list"
desk --demo-desk --demo-desk-view notes --demo-notes-style list
try 85 "one list" up "$l"
shot list
from="$(win "$l")"
try 86 "it's dragged" hand drag --in "$l" "To do" -500 150 1
try 86 "whole" event "note carried whole"
sleep 1
try 86 "and stays where it's dropped" near "$(moved "$from" -500 150)" "$(win "$l")" 6

try 88 "it says how many more there are" there "+4 more"
try 87 "a task is ticked" hand click --in "$l" --by "~Business Case Analysis" --role button "Done"
sleep 0.25; shot list-crossed
try 87 "it's off the list" event "desk list ticked"
sleep 1
try 87 "gone" is "$(hand count --in "$l" "Business Case Analysis")" 0
try 88 "three more now" there "+3 more"
try 87 "Undo" hand press --in "Listy: Undo" --role button "~Undo"
try 87 "it's back" there "+4 more"
sleep 0.8
try 87 "ticked again" hand click --in "$l" --by "~Business Case Analysis" --role button "Done"
sleep 3
try 87 "gone again" is "$(hand count --in "$l" "Business Case Analysis")" 0
try 87 "Undo again" hand press --in "Listy: Undo" --role button "~Undo"
sleep 2
# One after the other: nothing moves until the last one.
try 87 "three ticked in a row" hand click --in "$l" --by "~Business Case Analysis" --role button "Done"
sleep 0.4; try 87 "the second" hand click --in "$l" --by "~Quiz 4: Ratio Analysis" --role button "Done"
sleep 0.4; try 87 "the third" hand click --in "$l" --by "~Data Privacy Notice form" --role button "Done"
sleep 0.5; shot list-three
try 87 "they stay until you stop" hand find --in "$l" "~Quiz 4: Ratio Analysis"
sleep 3
try 87 "all three are gone" is "$(hand count --in "$l" "~Quiz 4: Ratio Analysis")$(hand count --in "$l" "Business Case Analysis")$(hand count --in "$l" "Data Privacy Notice form")" 000
try 87 "one Undo" hand press --in "Listy: Undo" --role button "~Undo"
sleep 2
for t in "Business Case Analysis" "Quiz 4: Ratio Analysis" "Data Privacy Notice form"; do try 87 "brings back $t" hand find --in "$l" "$t"; done
try 87 "ticked by itself again" hand click --in "$l" --by "~Business Case Analysis" --role button "Done"
sleep 9
try 87 "a click opens a task" hand click --in "$l" "Quiz 4: Ratio Analysis"
try 87 "its card is up" event "task card open"
sleep 0.6; hand key esc; sleep 0.6
try 87 "a new line" hand click --in "$l" "+ New task"
try 87 "is ready" event "desk list writing"
hand type "Water the plants today 11:50pm"; sleep 0.3; shot list-writing; hand key return; sleep 0.8
try 87 "the new task is on its day, at the top" there "Water the plants"
hand type "Sharpen pencils today 11:55pm"; bare
try 87 "and the next line is kept with a click elsewhere" there "Sharpen pencils"
for c in Pink Green; do
    try 89 "Color, $c" on "$l" "To do" "Color" "$c"
    sleep 0.5; shot "list-$c"
done
try 87 "New task, from the menu" on "$l" "To do" "New task"
sleep 0.4; hand type "Buy stamps today 11:56pm"; hand key return esc; sleep 0.8
try 87 "it's there" there "Buy stamps"
row() { on "$l" "$@"; }
try 87 "a line's own menu: Start cooking" row "Water the plants" "Start cooking"
try 87 "it's marked" there "Cooking"
try 87 "Delete" row "Sharpen pencils" "Delete"
sleep 0.8
try 87 "it's gone" is "$(hand count --in "$l" "Sharpen pencils")" 0
try 87 "Undo" hand press --in "Listy: Undo" --role button "~Undo"
sleep 0.8
try 87 "it's back" hand find --in "$l" "Sharpen pencils"
try 88 "“more” opens the Tasks page" hand click --in "$l" "~ more"
sleep 1.5
try 88 "and there it is" there "Tasks"
shot list-more
