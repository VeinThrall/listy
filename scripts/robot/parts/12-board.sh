# The board of sticky notes on Today, and the list that takes its place.
start --demo-page today
hand show "Sticky notes"; sleep 0.5
# A click on the board itself, between the notes.
board() { hand click "Sticky notes" 152 70; sleep 0.8; }
try 20 "the board has its notes" there "Task note: Print NSTP waiver"
try 20 "a new note is added" hand press "New note (it's a task too)"
sleep 0.8
hand type "Return the lab keys"; sleep 0.4
board
shot board-new
try 20 "and it stays" there "Task note: Return the lab keys"

try 20 "a click on a note starts writing on it" hand click "Task note: Buy index cards"
sleep 0.8
hand key cmd+down; hand type " and tape"; sleep 0.3
board
try 20 "what was written is kept" there "~Buy index cards and tape"

at="$(hand find "Task note: Print NSTP waiver")"
try 20 "a note is dragged" hand drag "Task note: Print NSTP waiver" 60 40
sleep 1.2
now="$(hand find "Task note: Print NSTP waiver")"
try 20 "and stays where it's dropped ($at, now $now)" test "$at" != "$now"

# Its menu.
pick() { local t="$1"; shift; hand right "Task note: $t" && sleep 0.7 && hand choose "$@" && sleep 0.6; }
hand right "Task note: Email Ms. Reyes"; sleep 0.8; hand tree | grep MenuItem; shot board-menu; hand key esc; sleep 0.4
try 20 "another color" pick "Email Ms. Reyes" "Color" "Blue"
sleep 0.5; shot board-color
try 21 "Due… is in its menu" pick "Print NSTP waiver" "Due…"
sleep 1; shot board-due
try 21 "a due date is kept" hand press "Save"
sleep 1
shot board-dated
try 21 "Due… again" pick "Print NSTP waiver" "Due…"
sleep 1
try 21 "it can go without one" hand press "No due date"
sleep 0.8
try 21 "Due… once more" pick "Print NSTP waiver" "Due…"
sleep 1; hand key up; sleep 0.4; board
try 21 "a day that's picked is kept by just clicking away" there "~Feb "
# (That's weeks away, and what's that far off isn't on the list yet.)
pick "Print NSTP waiver" "Due…"; sleep 1; hand press "No due date"; sleep 0.8
try 20 "Take off the board" pick "Print NSTP waiver" "Take off the board"
try 20 "it's off the board" gone "Task note: Print NSTP waiver"
hand key cmd+2; sleep 1
try 20 "and still on your list" there "~Print NSTP waiver"
hand key cmd+1; sleep 1; hand show "Sticky notes"; sleep 0.4
try 20 "Delete" pick "Return the lab keys" "Delete"
try 20 "it's off the board" gone "Task note: Return the lab keys"
try 20 "Undo" hand press --in "Listy: Undo" --role button "~Undo"
try 20 "it's back" there "Task note: Return the lab keys"
try 20 "Delete, for good" pick "Return the lab keys" "Delete"
sleep 1
try 20 "another new note" hand press "New note (it's a task too)"
sleep 0.8; hand type "Essay outline jan 8 5pm"; sleep 0.4; board
try 20 "that says when it's due: the day is taken out of its title" there "Task note: Essay outline"
shot board-said
try 20 "it's gone" gone "~Return the lab keys" 9

try 22 "a note is ticked" hand press --by "Task note: Email Ms. Reyes" --role button "Done"
sleep 3.5
shot board-burnt
try 22 "Undo is offered" there "Undo"
try 22 "Undo" hand press "Undo"
try 22 "it's back on the board" there "Task note: Email Ms. Reyes"

start --demo-page today --demo-tasks-view both --demo-notes-style list
try 23 "with one list, there's no board" gone "Sticky notes" 2
try 23 "and what was on it is on the page" there "~Print NSTP waiver"
shot today-list-style
