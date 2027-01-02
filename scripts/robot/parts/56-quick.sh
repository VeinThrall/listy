# Ticking one after the other without looking: every tick has to land on the task that was there when you started.
# boxes TASK…: where each one's box is. quick: clicks there, half a second apart.
boxes() { spots=(); local t; for t in "$@"; do spots+=("$(hand show --by "~$t" --role button "Done" | awk '{ print int($1 + $3 / 2), int($2 + $4 / 2) }')"); done; echo "boxes: ${spots[*]}"; }
# (In one call: with one for each click, a slow Mac took up to 1.7 s between two, and by then the list has closed up.)
# shellcheck disable=SC2048,SC2086
quick() { hand clicksat ${spots[*]} --pause 0.5; }

start --demo-page orders --demo-tasks-view notes --demo-notes-style list
boxes "Reflection Journal: Week 10" "Business Case Analysis" "Quiz 4: Ratio Analysis"
try 46 "three lines ticked quickly" quick
sleep 0.4; shot quick-list
try 46 "one Undo for all" there "3 tasks"
for t in "Reflection Journal: Week 10" "Business Case Analysis" "Quiz 4: Ratio Analysis"; do try 46 "$t is done" gone "~$t" 2; done
try 46 "the one after them isn't" there "~Data Privacy Notice form"
try 47 "Undo" hand press "Undo"
for t in "Reflection Journal: Week 10" "Business Case Analysis" "Quiz 4: Ratio Analysis"; do try 47 "$t is back" there "~$t"; done

start --demo-page orders --demo-tasks-view notes --demo-notes-style each
boxes "Reflection Journal: Week 10" "Business Case Analysis" "Quiz 4: Ratio Analysis"
try 45 "three notes ticked quickly" quick
sleep 1; shot quick-notes
try 45 "one Undo for all" there "3 tasks" 8
for t in "Reflection Journal: Week 10" "Business Case Analysis" "Quiz 4: Ratio Analysis"; do try 45 "$t is done" gone "~$t" 2; done
try 45 "the one after them isn't" there "~Data Privacy Notice form"
shot quick-notes-after

start --demo-page today
hand key cmd+w; sleep 1
hand status; sleep 1.2
boxes "Email Ms. Reyes" "Business Case Analysis" "Quiz 4: Ratio Analysis"
try 111 "three ticked quickly in the menu bar" quick
sleep 0.3; shot quick-menubar
try 111 "one Undo for all" there "3 tasks"
for t in "Email Ms. Reyes" "Business Case Analysis" "Quiz 4: Ratio Analysis"; do try 111 "$t is done" gone "~$t" 2; done
try 111 "the one after them isn't" there "~Group call for FDNMANP"
try 111 "Undo" hand press "Undo"; sleep 1
hand key esc; sleep 0.6

hand key ctrl+alt+space; sleep 1.2
boxes "Business Case Analysis" "Quiz 4: Ratio Analysis"
try 104 "two ticked quickly on the quick bar" quick
sleep 0.3; shot quick-peek
try 104 "one Undo for both" there "2 tasks"
try 104 "the one after them isn't" there "~Group call for FDNMANP"
shot quick-peek-after
try 104 "Undo" hand press --in "Listy: Undo" --role button "~Undo"
hand key esc; sleep 0.6

# On the rail a done ticket flies off at once, and its place stays free.
start --demo-page orders --demo-tasks-view rail
boxes "Reflection Journal: Week 10" "Business Case Analysis" "Quiz 4: Ratio Analysis"
try 44 "three tickets ticked quickly" quick
sleep 0.4; shot quick-rail
sleep 3; shot quick-rail-after
for t in "Reflection Journal: Week 10" "Business Case Analysis" "Quiz 4: Ratio Analysis"; do try 44 "$t is done" gone "~$t" 9; done
for t in "Data Privacy Notice form" "Group case presentation"; do try 44 "$t isn't" there "~$t"; done
