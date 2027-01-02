# Without opening Listy: the quick bar, the tab, a task's card, and the menu bar.
start --demo-page today --demo-desk --demo-desk-view both
hand key cmd+w; sleep 1
hand key ctrl+alt+space; sleep 1.2; shot peek
try 104 "the keys bring everything in front" event "peek up"
try 104 "the quick bar is there" there "Quick bar"
echo "     (Listy says: $(grep peek "$EVENTS" | tail -3 | tr '\n' ' '))"
hand type "midterm"; sleep 0.8; shot peek-search
try 105 "part of a name finds the task" there "~Midterm Exam"
hand key down; sleep 0.4; hand key return; sleep 1.5; shot card
try 105 "the down arrow and Return open its card" event "task card open"
try 108 "its buttons are there" there "~Start the focus timer"
hand tree | grep -iE 'button' | head -30
hand key esc; sleep 1
try 108 "Esc closes it" event "task card closed"
# (The quick bar is still up behind the card.)
there "Quick bar" 1 2>/dev/null || { hand key ctrl+alt+space; sleep 1.2; }
hand key cmd+a; hand type "Buy stamps saturday 10am"; sleep 0.6; shot peek-new; hand key return; sleep 1.2
hand key esc; sleep 0.8
hand status; sleep 1.2
try 106 "a new task typed there is added" there "~Buy stamps"
shot menubar

try 110 "how many are due" has "$(hand tree | grep MenuExtra)" "due today or late"
try 111 "a task is ticked there" hand press --by "~Business Case Analysis" --role button "Done"
try 111 "it goes, with Undo" there "Undo"
try 111 "Undo" hand press "Undo"
sleep 0.6
try 111 "it's back" there "~Business Case Analysis"
try 112 "MORE" hand press "~more: list them"
sleep 0.6
try 112 "lists everything" there "EVERYTHING"
shot menubar-all
hand click "New task" --role textfield; hand type "Pay the lab fee friday"; hand key return; sleep 1
try 113 "a task is added there" there "~Pay the lab fee"
try 114 "Settings" hand press "Settings"
sleep 2; shot settings-from-menubar
try 114 "opens" there "General"
hand key cmd+w; sleep 0.6
hand status; sleep 1; hand press "Quit Listy"; sleep 2
try 114 "Quit" bash -c "! kill -0 $PID 2>/dev/null"
PID=""
