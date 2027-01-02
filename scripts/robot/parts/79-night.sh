# What takes a night, a day or no internet: the Mac asleep with a timer going and with your paper on the desktop, the prep sheet that saves
# itself when an exam is near, and every page without a connection.
. "$HERE/desk.sh"
. "$HERE/real.sh"
own_clock
today="$(manila +%Y-%m-%d)"; tomorrow="$(manila -v+1d +%Y-%m-%d)"
mac_clock "$today 10:00:00"

# A timer, and the Mac sleeps in between.
start --demo-page today --demo-desk --demo-desk-view rail
hand key cmd+k; sleep 1.2
try 77 "25 minutes" hand press "25 minutes"; sleep 0.4
try 77 "for a ticket" hand press "~Ticket: "; sleep 0.8
hand press --role button "~Print NSTP waiver"; sleep 0.8
try 77 "Start" hand press "Start"
asleep "$today 10:10:30"
try 77 "ten minutes of sleep later there are fourteen left" there "~14:"
shot night-timer
asleep "$today 10:40:00"
try 77 "asleep past its end, the time is up" there "ORDER UP"
hand press "~Back"; sleep 1
hand key cmd+5; sleep 1.2; shot night-report
try 77 "and on the report" there "~25m"
hand key cmd+1; sleep 1
try 50 "Today is today" there "$(manila "+%A, %B %-d")"
hand key cmd+2; sleep 1
try 54 "nothing is missed yet" gone "~missed: see them" 1

# The night.
asleep "$tomorrow 07:10:00"
# (Within a few seconds: not when the next minute is up.)
try 54 "in the morning what was for last night is missed" there "1 missed: see them"
try 79 "on the desktop's rail as well" there "~Reflection Journal: Week 10, missed" 2 --in "Listy rail"
hand key cmd+1; sleep 1; shot night-morning
try 50 "Today is the next day" there "$(manila "+%A, %B %-d")" 6
try 50 "what was for tomorrow is for today" there "~Business Case Analysis"
hand status; sleep 1
try 112 "the menu bar says one is late" there "1 late: see them"
hand key esc; sleep 0.5
quit

# The prep sheet of an exam that's near saves itself. (On your own Mac macOS asks first whether Listy may use your Documents folder. On
# GitHub's Macs it lets every app.)
sheets() { find "$HOME/Documents/Listy Prep" -name "Prep sheet.md" -exec stat -f "%i %m %N" {} \; 2>/dev/null; }
if can_answer; then
was_zone="$(readlink /etc/localtime | sed 's|.*zoneinfo/||')"
sudo systemsetup -settimezone Asia/Manila 2>&1 | grep -v "^Set TimeZone\|Error:-99"
make_real; wipe; calendars make > /dev/null; calendars paper; answer "$ID" yes
real; paste_invite "$(invite 60)"; sleep 2; hand press "Skip the setup"; sleep 1.5
if [ "$(setting appleEnabled)" != true ]; then hand menu Go Connections; sleep 1.2; hand press --role checkbox "Show calendar events"; sleep 2; fi
hand key cmd+2; sleep 1
try 68 "the exam is a ticket" there "~Paper exam robots" 8
sleep 4; try 68 "five days before there's no sheet yet" is "$(sheets)" ""
asleep "$(manila -v+3d +%Y-%m-%d) 08:00:00"
hand key cmd+r; sleep 5
first="$(sheets)"; echo "$first"
try 68 "two days before it's there by itself" has "$first" "Paper exam robots"
find "$HOME/Documents/Listy Prep" -name "Prep sheet.md" -exec cat {} \; | head -20
hand key cmd+r; sleep 5
try 68 "and it's saved only once" is "$(sheets)" "$first"
quit
true_clock
sudo systemsetup -settimezone "${was_zone:-GMT}" 2>&1 | grep -v "^Set TimeZone\|Error:-99"
else echo "NOT TRIED: the prep sheet that saves itself. This Mac has no calendars for the robot."; make_real; fi

# Every page without a connection, and whether Listy tries to get out at all.
offline
cut="$(date '+%Y-%m-%d %H:%M:%S')"
: > "$EVENTS"
sandbox-exec -p '(version 1)(allow default)(deny network-outbound (remote ip "*:*"))' "$APP/Contents/MacOS/Listy" -ApplePersistenceIgnoreState YES --demo --demo-page today --demo-desk > "$WORK/alone.txt" 2>&1 &
sleep 5; PID="$(pgrep -n -x Listy)"
try 137 "without the internet Listy opens" alive
open -a "$APP"; sleep 1.5
i=0
for name in "$(manila "+%A, %B %-d")" "Tasks" "Calendar" "Exam Prep" "Report"; do
    i=$((i + 1)); hand key "cmd+$i"; sleep 1
    try 137 "page $i" there "$name"
done
hand menu Go Connections; sleep 1; try 137 "Connections" there "Calendars"
hand key "cmd+,"; sleep 1.5; try 137 "Settings" there "General"; hand key cmd+w; sleep 0.6
hand key cmd+2; sleep 0.8; hand key cmd+n; sleep 1.2; hand type "Robot offline tomorrow 6pm"; sleep 0.6; hand key return; sleep 1.5
try 137 "a new task" there "~Robot offline"
try 137 "ticked" hand press --by "~Robot offline" --role button "Done"
try 137 "it goes" gone "~Robot offline" 12
shot night-offline
/usr/bin/log show --start "$cut" --style compact --predicate 'process == "kernel" AND eventMessage CONTAINS "Listy" AND eventMessage CONTAINS "network"' 2>/dev/null | tail -n +2 | head -5 | tee "$WORK/out.txt"
try 139 "it never tried to reach anything" test ! -s "$WORK/out.txt"
