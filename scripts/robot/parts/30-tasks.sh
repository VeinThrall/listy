# The Tasks page: each way to see your tasks, ticking, writing, cooking, the spike, the stations.
start --demo-page orders --demo-tasks-view rail
shot tasks-rail
for t in "Reflection Journal: Week 10" "Business Case Analysis" "Midterm Exam" "Print NSTP waiver"; do
    try 40 "a ticket for $t" there "~$t"
done
try 44 "a ticket is ticked" hand press --by "~Business Case Analysis" --role button "Done"
sleep 2; shot tasks-spiked
try 44 "Undo is offered" there "Undo"
try 44 "4 on the spike" there "~4 of 7 done tickets"
try 47 "Undo" hand press "Undo"
try 47 "the ticket is back" there "~Business Case Analysis"

try 48 "a click on a ticket" hand click "~Data Privacy Notice form"
sleep 0.8; hand type "Ask at the front desk"; sleep 0.3
hand click "~Reflection Journal: Week 10" 0 -200 2>/dev/null
hand key cmd+1; sleep 0.8; hand key cmd+2; sleep 1.2
try 48 "what was written is kept" there "~Ask at the front desk"

try 49 "the pan" hand press --by "~Quiz 4: Ratio Analysis" --role button "Start cooking"
sleep 0.8
try 49 "it's cooking" there "Stop cooking"
try 49 "the timer is offered" hand press "Focus timer" --by "~Quiz 4: Ratio Analysis"
sleep 1; shot timer-from-ticket
try 49 "and it's on that task" there "~Ticket: Quiz 4"
hand key esc; sleep 0.8

menu() { hand press --by "~$1" --role menubutton "More" && sleep 0.7 && hand press --role menuitem "$2"; }
try 50 "Pin to Today's board" menu "Email Ms. Reyes" "~board"
sleep 0.5

# The stations above the rail.
hand tree | grep -iE 'exam|quiz|assignment' | head -20
try 51 "a station is picked" hand press --role button "~Quiz,"
sleep 0.8; shot tasks-station
try 51 "only its tasks show" gone "~Group case presentation" 3
hand press --role button "~Quiz,"; sleep 0.5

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
sleep 1.5; shot tasks-list-ticked
try 46 "with Undo" there "Undo"
try 47 "Undo" hand press "Undo"
sleep 0.8
try 47 "the line is back" there "~Business Case Analysis"

for style in each list; do
    start --demo-page orders --demo-tasks-view both --demo-notes-style $style
    shot tasks-both-$style
    try 43 "both, $style: calendar tasks and your own" there "~Midterm Exam"
    try 43 "both, $style: your own" there "~Print NSTP waiver"
done

try 55 "the picture button" hand press "How your tasks look"
sleep 1; shot look-picker
for look in "Rail" "Notes" "Both"; do hand names "$look" | head -2; done
