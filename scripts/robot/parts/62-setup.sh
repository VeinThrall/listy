# The setup, the calendar permission, and the calendars themselves.
. "$HERE/real.sh"
connections() { hand menu Go Connections; sleep 1.2; }
options() { connections; there "Hide the options" 1 2>/dev/null || hand press "Options"; sleep 0.8; }
make_real; wipe
calendars make
answer "$ID" ask
real; paste_invite "$(invite 30)"; sleep 2
try 9 "the setup is there" there "Allow"
if by_hand; then   # (macOS 27: its question comes up.)
    hand press "Allow"; sleep 2; shot question
    try 12 "Allow brings macOS's question" question yes
    sleep 2; shot question-after
    try 12 "allowed, the setup stops asking" gone "Allow" 5
    try 12 "and the calendars are on" saved appleEnabled true
fi
# (macOS's own question never comes up on GitHub's Macs: their icon service is stuck, and the question has an icon on it. So the
# parts after this set the answer themselves, see answer in real.sh. The question was seen on a real Mac on 31 Dec 2026.)

quit; answer "$ID" no; wipe
real; paste_invite "$(invite 30)"; sleep 2; shot setup-refused
try 12 "refused, it says where to change it" there "Open System Settings"
try 12 "the setup goes on" hand press "Next|Skip for now"
sleep 1; shot setup-look
try 9 "Back" hand press "Back"
sleep 1
try 9 "goes back" there "Open System Settings"
hand double "Next|Skip for now" --pause 0.3; sleep 1
try 10 "a double click on the arrow goes one step on" there "Step 2 of 3" 3
try 10 "Sticky notes is picked" hand press --role button "Sticky notes"
sleep 0.5
hand press --role button "Both"; sleep 0.6; shot setup-both
for look in "Corner café:cafe" "Green kitchen:tiles" "Pastry case:pastry" "Evening café:evening" "Kitchen:kitchen"; do
    try 10 "${look%:*} in the setup" hand press --role button "${look%:*}"
    try 10 "${look%:*} is kept" saved railLook "${look#*:}"
    sleep 0.6; shot "setup-${look#*:}" 800
    try 10 "still on the step for looks" there "Step 2 of 3" 3
done
hand press --role button "Sticky notes"; sleep 0.6; hand press "Next"; sleep 1
try 9 "the last step" there "Step 3 of 3"
try 9 "Start closes the setup" hand press "Start"
sleep 1.5
try 9 "and it's gone" gone "Step 3 of 3"
hand key cmd+2; sleep 1; shot setup-chosen
try 10 "the choice is kept" saved tasksView notes
connections; shot connections-refused
try 12 "Connections says it's not allowed" there "~Not allowed"
try 12 "and offers the way" there "Open System Settings"
settings_page General
try 14 "Show the setup again" hand press "Show the setup again"
sleep 1.5
try 14 "it's back" there "Step 1 of 3"
hand press "Skip the setup"; sleep 1
try 14 "your choice is still there" saved tasksView notes

quit; answer "$ID" yes
new_line="$(date -u +%H:%M:%S)"; real; connections; shot connections-allowed; hand tree | grep -A60 "Connections" | head -50
try 122 "allowed since, the switch is there" there "Show calendar events" 4
[ "$(setting appleEnabled)" = true ] || { hand press --role checkbox "Show calendar events"; echo "it was off"; }
options; shot connections-on
try 123 "both calendars are listed" there "Robot school"
try 123 "both calendars are listed" there "Robot home"
hand key cmd+3; sleep 1; shot calendar-real
try 122 "an event shows" there "~Dentist robots" 8
try 122 "and the quiz" there "~Quiz 7"
options
try 123 "one is taken off" hand press --role button "Robot home"
hand key cmd+3; sleep 2
try 123 "its events go" gone "~Dentist robots"
try 123 "the other's stay" there "~Quiz 7"
options; for c in "Robot school" "Calendar" "Birthdays" "US Holidays"; do hand press --role button --by "Birthdays" "$c"; sleep 0.4; done; shot connections-none
try 123 "with none, it's off" saved appleEnabled false
hand key cmd+3; sleep 2
try 123 "and nothing shows" gone "~Quiz 7"
connections
[ "$(setting appleEnabled)" = false ] && try 124 "on again" hand press --role checkbox "Show calendar events"
hand key cmd+3; sleep 1
try 124 "it comes back" there "~Quiz 7" 8
calendars add
try 126 "what's added in the Calendar app comes by itself" there "~Swimming robots" 12

try 64 "without editing there's no New event" gone "New calendar event|New event" 1
options
sleep 0.6; hand tree | grep -i "checkbox\|Let Listy"
try 63 "editing is switched on" hand press --role checkbox --nth 2 "0|1"
try 63 "and kept" saved appleWriteEnabled true
hand key cmd+3; sleep 1; hand press "Forward"; sleep 1
try 62 "New event, from the week after" hand press "New calendar event|New event"
sleep 1.2; shot new-event; hand tree | grep -A40 "Sheet" | head -40
hand click --role textfield "Title"; hand type "Robot meeting"; sleep 0.3
try 63 "saved" hand press "Save to your calendar"
sleep 2.5; shot event-added
made="$(calendars list)"; echo "$made"
try 63 "it's in the Mac's calendar" has "$made" "Robot meeting"
week="$(date -v+7d +%Y-%m-%d)"; day="$(echo "$made" | grep "Robot meeting" | cut -d'|' -f3 | cut -c2-11)"
try 62 "it starts in the week looked at ($day)" test "$day" ">" "$(date +%Y-%m-%d)"
try 63 "it's on the page" there "~Robot meeting"
hand press --role button "~Robot meeting"; sleep 1; hand press "Edit"; sleep 1.2
hand click --role textfield "Title"; hand key cmd+a; hand type "Robot dinner"
try 63 "its name is changed" hand press "Save to your calendar"
sleep 2.5
try 63 "in the Mac's calendar too" has "$(calendars list)" "Robot dinner"
hand press "Close" 2>/dev/null; sleep 0.6
hand press --role button "~Robot dinner"; sleep 1; hand press --role button "Delete"; sleep 1; shot event-delete
try 63 "deleting asks first" there "~Delete from"
try 63 "yes" hand press --role button "~Delete from"
sleep 2.5
try 63 "it's gone from the Mac's calendar" hasnt "$(calendars list)" "Robot dinner"

hand key cmd+1; sleep 0.6; hand key cmd+3; sleep 1; hand press --role radiobutton "Month"; sleep 1
hand key cmd+r; sleep 2
try 126 "⌘R reads again" there "~Quiz 7"
# Taken away in System Settings.
quit; answer "$ID" no; real
hand key cmd+3; sleep 1; hand key cmd+r; sleep 3; shot taken-page
hand names "~Quiz 7" | head -3
connections; shot connections-taken; hand tree | grep -iE "allow|calendar" | head
try 125 "it says it isn't allowed" there "~Not allowed"
try 125 "and offers the way back" there "Open System Settings"
quit; answer "$ID" yes; real; hand key cmd+3; sleep 1
try 125 "given back, it's there again" there "~Quiz 7" 8
offline
