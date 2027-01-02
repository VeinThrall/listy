# The Tasks page: each way to see your tasks, ticking, writing, cooking, the spike, the stations.
start --demo-page orders --demo-tasks-view rail
shot tasks-rail
for t in "Reflection Journal: Week 10" "Business Case Analysis" "Midterm Exam" "Print NSTP waiver"; do
    try 40 "a ticket for $t" there "~$t"
done
try 44 "a ticket is ticked" hand press --by "~Business Case Analysis" --role button "Done"
try 44 "Undo is offered" there "Undo"
try 44 "one more on the spike" there "~5 of 7 done tickets"
# (No picture before this: the slip goes after a few seconds, and on a slow Mac all of that took longer.)
try 47 "Undo" hand press "Undo"
try 47 "the ticket is back" there "~Business Case Analysis"

try 48 "a click on a ticket" hand click "~Data Privacy Notice form"
sleep 0.8; hand type "Ask at the front desk"; sleep 0.3
hand key cmd+1; sleep 0.8; hand key cmd+2; sleep 1.2
try 48 "what was written is kept" there "~Ask at the front desk"

try 49 "the pan" hand press --by "~Quiz 4: Ratio Analysis" --role button "Start cooking"
sleep 0.8
try 49 "it's cooking" there "Stop cooking"
shot tasks-cooking
try 49 "the timer is offered" hand press "Focus timer" --by "~Quiz 4: Ratio Analysis"
sleep 1; shot timer-from-ticket
try 49 "and it's on that task" there "~Ticket: Quiz 4"
hand key esc; sleep 0.8

try 50 "a task is pinned to Today's board, or taken off" menu "Email Ms. Reyes" "~board"
hand key cmd+1; sleep 1.2
try 50 "and Today shows it" gone "Task note: Email Ms. Reyes" 3
hand key cmd+2; sleep 1.2

# The stations above the rail.
try 51 "a station is picked" hand press --role button "~Quiz, "
sleep 0.8; shot tasks-station
try 51 "only its tasks show" gone "~Group case presentation" 3
try 51 "and all of them again" hand press --role button "~All, "
try 51 "they're back" there "~Group case presentation"

start --demo-page orders --demo-tasks-view notes
shot tasks-notes
try 41 "a note for each task" there "~Midterm Exam"
try 45 "a note is ticked" hand press --by "~Business Case Analysis" --role button "Done"
sleep 3.5
try 45 "it's gone, with Undo" there "Undo"
try 47 "Undo" hand press "Undo"
sleep 0.8
try 47 "the note is back" there "~Business Case Analysis"
try 48 "a click on a note" hand click "~Print NSTP waiver"
sleep 0.8; hand key cmd+down; hand type " today"; hand key cmd+1; sleep 0.8; hand key cmd+2; sleep 1.2
try 48 "what was written on it is kept" there "~today"

start --demo-page orders --demo-tasks-view notes --demo-notes-style list
shot tasks-list
try 42 "the list has every task" there "~Midterm Exam"
try 46 "a line is ticked" hand press --by "~Business Case Analysis" --role button "Done"
sleep 3; shot tasks-list-ticked
try 46 "with Undo" there "Undo"
try 47 "Undo" hand press "Undo"
sleep 0.8
try 47 "the line is back" there "~Business Case Analysis"

# Taken back while the line is still fading out, it can be ticked again.
quick() { hand press --by "~$1" --role button "Done"; for _ in $(seq 1 40); do hand press "Undo" 2>/dev/null && return 0; sleep 0.05; done; return 1; }
try 47 "ticked and taken back at once" quick "Data Privacy Notice form"
sleep 1
try 47 "it's still there" there "~Data Privacy Notice form"
hand press --by "~Data Privacy Notice form" --role button "Done"; sleep 1.5
try 47 "and can be ticked again" gone "~Data Privacy Notice form, in"

for style in each list; do
    start --demo-page orders --demo-tasks-view both --demo-notes-style $style
    shot tasks-both-$style
    try 43 "both, $style: calendar tasks and your own" there "~Midterm Exam"
    try 43 "both, $style: your own" there "~Print NSTP waiver"
done

try 55 "the picture button" hand press "How your tasks look"
sleep 1; shot look-picker
hand tree | grep -iE 'rail|note|both|list|each' | head -20
try 55 "sticky notes" hand press --role button "Sticky notes"
sleep 1; hand key esc; sleep 0.8; shot look-picked
try 55 "esc closes the pictures after picking one" gone "On the desktop"
hand press "How your tasks look"; sleep 1
try 55 "they're back" there "On the desktop"
hand key esc; sleep 0.8
try 55 "esc closes them with nothing picked too" gone "On the desktop"
try 55 "the page changes at once" gone "~Order spike"
