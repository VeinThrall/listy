# The rooms around the rail (Corner café, Green kitchen, Pastry case, Evening café): each one picked with a click, and
# everything on the Tasks page still working in it. (With things moving, as on most Macs: the new room opens in a circle, and a
# done ticket flies.)
./scripts/usual-mac.sh
start --demo-page orders --demo-tasks-view rail --demo-spike 2
# How many done tickets there are, wherever the room keeps them: "2 of 7".
held() { hand value "~ of 7 done tickets" 2>/dev/null | grep -oE '[0-9]+ of 7' | head -1 | cut -d' ' -f1; }
# The button at the top of the page, then the picture of that look. (A new room closes the pictures.)
pick() {
    hand press "How your tasks look" && sleep 1.2 && hand click --role button "$1" || return 1
    sleep 3.2
    hand gone "Chef's board" 1 2>/dev/null || { hand key esc; sleep 0.8; }
}
while IFS='|' read -r room keeps finish ticket new <&3; do
    try R1 "$room is picked with a click" pick "$room"
    try R1 "$room: Listy keeps running" alive
    try R1 "$room: done tickets go into the $keeps" there "~$keeps, "
    before="$(held)"
    try R2 "$room: a ticket is ticked" hand press --by "~$ticket" --role button "Done"
    sleep 1.4
    try R2 "$room: one more in the $keeps (${before:-none} before)" is "$(held)" "$((before + 1))"
    try R2 "$room: Undo" hand press "Undo"
    try R2 "$room: it's back on the rail" there "~$ticket"
    try R2 "$room: and out of the $keeps" is "$(held)" "$before"
    try R3 "$room: the pan" hand press --by "~$ticket" --role button "Start cooking"
    try R3 "$room: it's cooking" there "Stop cooking"
    hand press "Stop cooking"; sleep 0.5
    try R4 "$room: a click on a ticket" hand click "~$ticket"
    sleep 0.8; hand type "Seen in $room"; sleep 0.3
    for page in 1 3 4 5; do hand key "cmd+$page"; sleep 1.2; try R5 "$room: page $page" alive; done
    hand key cmd+2; sleep 1.4
    try R4 "$room: what was written is kept" there "~Seen in $room"
    hand key cmd+k; sleep 1
    try R6 "$room: the timer opens" there "Time left"
    hand key esc; sleep 0.8
    hand key cmd+n; sleep 1; hand type "$new friday 3pm"; sleep 0.6
    hand press --role button "Add"; sleep 1.4
    try R7 "$room: a new task hangs on the rail" there "~$new"
    : > "$EVENTS"
    try R8 "$room: a ticket is done" hand press --by "~$ticket" --role button "Done"
    sleep 1.6; shot "room-$keeps"
    try R8 "$room: “${finish}”" hand press "$finish"
    sleep 5.5
    try R8 "$room: that worked" event "spike burned"
    try R8 "$room: and it starts again with none" is "$(held)" 0
done 3<<'ROOMS'
Corner café|Coffee jar|Make the coffee now|Business Case Analysis|Water the plants
Green kitchen|Order spike|Burn the done tickets now|Data Privacy Notice form|Return the tripod
Pastry case|Pastry box|Tie up the box now|Quiz 4: Ratio Analysis|Call the landlord
Evening café|Coffee card|Hand in the card now|Reflection Journal: Week 10|Sweep the porch
ROOMS
try R1 "back to the Kitchen" pick "Kitchen"
try R1 "its spike is back" there "~Order spike, "

# Two ticked quickly one after the other: both go in, and nothing moves up in between.
start --demo-page orders --demo-tasks-view rail --demo-rail-look cafe --demo-spike 2
box() { hand show --by "~$1" --role button "Done" | awk '{ print int($1 + $3 / 2), int($2 + $4 / 2) }'; }
both() { hand clickat $1 && sleep 0.25 && hand clickat $2; }
one="$(box "Business Case Analysis")"; two="$(box "Quiz 4: Ratio Analysis")"; before="$(held)"
try R12 "two tickets ticked quickly in a room" both "$one" "$two"
sleep 1.6; shot room-quick
try R12 "both are in the jar (${before:-none} before)" is "$(held)" "$((before + 2))"
try R12 "the one after them isn't" there "~Group call for FDNMANP"
sleep 6
try R12 "it's still there when the others have moved up" there "~Group call for FDNMANP"
for t in "Business Case Analysis" "Quiz 4: Ratio Analysis"; do try R12 "$t is off the rail" gone "~$t" 9; done
shot room-quick-after

# In a room, Listy draws the switches of the calendar and the report itself.
start --demo-page calendar --demo-rail-look evening
sleep 1
try R13 "the month is picked with a click" hand click --role button "Month"
sleep 1; shot room-month
try R13 "the month has the final exam" there "~Final Exam"
hand tree | grep -E '“(Week|Month)”' | head -4
try R13 "and the week again" hand click --role button "Week"
sleep 1
try R13 "the final exam isn't in this week" gone "~Final Exam" 1
hand key cmd+5; sleep 1.2
for week in "School week" "Week ahead"; do try R13 "the report's $week is picked with a click" hand click --role button "$week"; sleep 0.6; done
shot room-report
try R13 "Listy keeps running" alive

# In Settings: a room brings its own colors, and yours come back with another rail.
start --demo-page today --demo-rail-look pastry --demo-settings look
sleep 1
try R9 "in a room, it says whose colors they are" there "~has its own wall and colors"
try R9 "and no school to pick" gone "School" 1
try R9 "the Kitchen is picked" hand click --role button "Kitchen"
sleep 3
try R9 "the school can be picked again" there "~School"
for mode in "Dark" "Light"; do try R9 "$mode" hand press --role button "$mode"; sleep 1; done
try R9 "the Evening café is picked" hand click --role button "Evening café"
sleep 3; shot room-settings
try R9 "it's always evening there" there "~it's always evening there"
try R9 "Listy keeps running" alive

# Two picked right after each other (in slow motion, so the second comes while the first still opens): the last one counts.
start --demo-page today --demo-settings look --demo-slow 6
sleep 1
try R9 "a room is picked" hand click --role button "Corner café"
try R9 "and another one before that's open" hand click --role button "Evening café"
sleep 8
try R9 "the last one is on" there "~it's always evening there"

# In the setup, a room can be picked too, and you're still at the same step.
start --demo-page today --demo-onboarding look
try R10 "the setup asks how you'd like your tasks" there "How would you like your tasks?"
try R10 "the Pastry case is picked" hand click --role button "Pastry case"
sleep 3
try R10 "it's still at that step" there "How would you like your tasks?"
try R10 "Next" hand press --role button "Next"
try R10 "the last step" there "Two things to know"
try R10 "Start" hand press --role button "Start"
sleep 1.5
hand key cmd+2; sleep 1.4
try R10 "and the tasks are in that room" there "~Pastry box, "

# On the desktop, the rail and its tickets are the room's too.
for look in "cafe|Coffee jar" "tiles|Order spike" "pastry|Pastry box" "evening|Coffee card"; do
    start --demo-page today --demo-desk --demo-desk-view rail --demo-desk-only --demo-rail-look "${look%|*}" --demo-spike 2
    sleep 1.5; shot "room-desk-${look%|*}"
    try R11 "${look%|*}: a ticket is ticked on the desktop" hand press --by "~Business Case Analysis" --role button "Done"
    sleep 2.5
    try R11 "${look%|*}: Undo is offered there" there "Undo"
    try R11 "${look%|*}: Listy keeps running" alive
done
