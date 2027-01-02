# The New task window, and changing a task from its details.
start --demo-page orders
field="What do you need to do?"
# (The next Monday, 3 PM. On a Monday that's today, until three.)
mon=$(((8 - $(manila +%u)) % 7)); [ "$mon" -gt 0 ] || [ "$(manila +%-H)" -lt 15 ] || mon=7
try 26 "⌘N opens the New task window" hand key cmd+n
try 26 "its line is there" there "$field"
hand type "FDNECON quiz monday 3pm every week"; sleep 0.8
shot newtask
try 26 "More opens" hand press "More" --role disclosuretriangle
sleep 0.8; shot newtask-more
tree="$(hand tree)"
try 26 "the course is picked out" has "$tree" "FDNECON"
try 26 "the repeat is picked out" has "$tree" "week"
try 29 "Title, course, repeat, all day and note are there" has "$tree" "All day"
try 26 "Add" hand press --role button "Add"
sleep 1.2
hand names "~due Mon"; shot newtask-added
try 26 "it's on the rail, on Monday at 3" there "~due $(when $mon 15)"

hand key cmd+n; sleep 1; hand type "Call the dorm office, no due date"; sleep 0.5
try 27 "a task without a day" hand press --role button "Add"
sleep 1.2
try 27 "it hangs under No due date" there "~Call the dorm office, no due date"
shot newtask-anytime
hand key cmd+n; sleep 1; hand type "Read chapter 7 friday 6pm"; sleep 0.5
try 27 "No due date can be picked" hand press "No due date" --role button
sleep 0.4
try 27 "and the date goes" gone "Due" 3 --role datetimearea
shot newtask-nodate
hand key esc; sleep 0.8
try 26 "Esc closes the window" gone "$field"
try 26 "Esc closes it without adding" gone "~Read chapter 7"

# Details of your own task.
details() { menu "$1" "Details" && there "Close"; }
try 28 "a repeating task's details" details "due $(when $mon 15)"
try 28 "say how often" there "~week"
shot details-repeat
hand press "Close"; sleep 0.8
try 28 "the first one is ticked" hand press --by "~due $(when $mon 15)" --role button "Done"
sleep 2.5
try 28 "and the next one takes its place" there "~due $(when $((mon + 7)) 15)"
try 30 "a task's details open" details "Email Ms. Reyes"
shot details-mine
try 33 "a step is typed" hand click "Add a step"
hand type "Find the address"; hand key return; sleep 0.3
hand type "Write it"; hand key return; sleep 0.6
try 33 "both steps are there" there "~Write it"
try 33 "a step is ticked" hand press --role button "~Find the address"
sleep 0.4
try 33 "1 of 2 done" there "Steps, 1 of 2 done"
hand hover "~Write it"
try 33 "a step is removed" hand press --by "~Write it" "Remove this step"
try 33 "and it's gone" gone "~Write it"
# (Two quick clicks on a cross: the next step moves up under the pointer. It stays.)
hand click "Add a step"; hand type "Print it"; hand key return; sleep 0.3
hand type "Sign it"; hand key return; sleep 0.6; hand hover "~Print it"; sleep 0.3
hand double --by "~Print it" "Remove this step" --pause 0.3; sleep 0.6; shot details-steps
try 33 "a double click on a step's cross takes it off" gone "~Print it"
try 33 "and leaves the next one" there "~Sign it"
hand hover "~Sign it"; hand press --by "~Sign it" "Remove this step"; sleep 0.4
try 31 "Edit opens the task" hand press --role button "Edit"
sleep 1.4; shot details-edit
hand click "$field"; hand key cmd+a; hand type "Email the registrar"
try 31 "Save" hand press --role button "Save"
sleep 1.2
try 31 "its new name is on the rail" there "~Email the registrar"
try 31 "and the old one is gone" gone "~Email Ms. Reyes"
try 33 "its step is on the ticket" there "~Find the address"

try 34 "a calendar entry's details" details "Quiz 4: Ratio Analysis"
shot details-calendar
try 34 "a note is written on it" hand press "Add a note"
sleep 0.5; hand type "Bring the blue calculator"; hand key return; sleep 0.6
hand press "Close"; sleep 0.8
try 34 "it's on the ticket" there "~Bring the blue calculator"

try 37 "Delete, in the details" details "Buy index cards"
hand press --role button "Delete"; sleep 1
hand press "Close" 2>/dev/null; sleep 0.8
try 37 "it's gone from the rail" gone "~Buy index cards"
shot after-delete
hand key cmd+1; sleep 1.2
try 37 "and from Today" gone "~Buy index cards" 2
