# The board of sticky notes on Today, and the list that takes its place.
start --demo-page today
hand show "Sticky notes"; sleep 0.5
# A click on the board itself, between the notes.
board() { hand click "Sticky notes" 152 70; sleep 0.8; }
try 20 "the board has its notes" there "Task note: Print NSTP waiver"
try 20 "a new note is added, the way VoiceOver does it" hand voice "New note (it's a task too)"
sleep 1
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
hand key up; sleep 0.4; hand key esc; sleep 0.8
try 21 "esc closes it" gone "No due date"
try 21 "and the day stays as it was" gone "~Feb " 1
try 21 "and only that: the board is still there" there "Task note: Print NSTP waiver"
pick "Print NSTP waiver" "Due…"; sleep 1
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
# (With a click alone. A press that says it failed is followed by a click, and that made two notes, one after the other.)
try 20 "another new note" hand click "New note (it's a task too)"
sleep 0.8; hand typing 4; hand type "Essay outline jan 8 5pm"; sleep 0.4; board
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

start --demo-page today
hand show "Sticky notes"; sleep 0.5
# (On the heading, so that it never lands on one of the new notes.)
away() { hand click "Sticky notes"; sleep 0.8; }
# Several in a row: + again while the last one is still being written.
try 20 "+ for another" hand click "New note (it's a task too)"
sleep 0.8; hand type "Bring a stapler"; sleep 0.4
try 20 "+ again without clicking away first" hand click "New note (it's a task too)"
sleep 0.8
try 20 "the one before is kept" there "Task note: Bring a stapler"
try 20 "and there's a new one to write on" there "~Keep it"
hand type "Sharpen pencils"; sleep 0.4
shot board-row
away
try 20 "that one is kept too" there "Task note: Sharpen pencils"
try 20 "a quick double click on +" hand double "New note (it's a task too)"
sleep 0.8; hand type "Fill the water bottle"; sleep 0.4; away
try 20 "leaves one new note" there "Task note: Fill the water bottle"
hand click "New note (it's a task too)"; sleep 0.8; away
try 20 "a note with nothing on it goes away again" is "$(hand count "~Task note")" 7
