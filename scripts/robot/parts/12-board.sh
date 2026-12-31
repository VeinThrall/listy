# The board of sticky notes on Today, and the list that takes its place.
start --demo-page today
try 20 "the board has its notes" there "Task note: Print NSTP waiver"
try 20 "a new note is added" hand press "New note (it's a task too)"
sleep 0.8
hand type "Return the lab keys"; sleep 0.4
# A click on the board, away from the notes, keeps it.
hand click "Sticky notes"
hand key cmd+1; sleep 1
try 20 "and it stays" there "Task note: Return the lab keys"

try 20 "a click on a note starts writing on it" hand click "Task note: Buy index cards"
sleep 0.8
hand key cmd+right cmd+down; hand type " and tape"; sleep 0.3
hand click "Task note: Print NSTP waiver" 0 -70 2>/dev/null; hand click "Sticky notes"
sleep 0.8
try 20 "what was written is kept" there "~Buy index cards and tape"

at="$(hand find "Task note: Print NSTP waiver")"
try 20 "a note is dragged" hand drag "Task note: Print NSTP waiver" 160 60
sleep 1.2
now="$(hand find "Task note: Print NSTP waiver")"
try 20 "and stays where it's dropped ($at, now $now)" test "$at" != "$now"

# Its menu.
pick() { hand right "Task note: $1" && sleep 0.7 && hand press --role menuitem "$2"; }
try 20 "Color is in its menu" pick "Group call for FDNMANP" "Color"
sleep 0.6; hand tree | grep MenuItem | head -30; shot board-color
hand key esc esc; sleep 0.5
try 21 "Due… is in its menu" pick "Print NSTP waiver" "Due…"
sleep 1; shot board-due
try 21 "a due date is kept" hand press "Save"
sleep 1
try 21 "and it's on the note" there "~Today" 3
try 21 "Due… again" pick "Print NSTP waiver" "Due…"
sleep 1
try 21 "it can go without one" hand press "No due date"
try 20 "Take off the board" pick "Print NSTP waiver" "Take off the board"
try 20 "it's off the board" gone "Task note: Print NSTP waiver"
try 20 "and still on your list" there "~Print NSTP waiver"
try 20 "Delete" pick "Return the lab keys" "Delete"
try 20 "it's gone" gone "~Return the lab keys"

try 22 "a note is ticked" hand press --by "Task note: Email Ms. Reyes" --role button "Done"
sleep 3.5
shot board-burnt
try 22 "Undo is offered" there "Undo"
try 22 "Undo" hand press "Undo"
try 22 "it's back on the board" there "Task note: Email Ms. Reyes"

start --demo-page today --demo-notes-style list
try 23 "with one list, there's no board" gone "Sticky notes" 2
try 23 "and what was on it is on the page" there "~Print NSTP waiver"
shot today-list-style
