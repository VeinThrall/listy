# Another time zone while Listy is open, changes in the calendar underneath it, and the night from one month to the next.
. "$HERE/real.sh"
# mac_zone ZONE: this Mac is there now, as when you land.
mac_zone() { sudo systemsetup -settimezone "$1" 2>&1 | grep -v "^Set TimeZone\|Error:-99"; sudo notifyutil -p com.apple.system.timezone; sleep 3; echo "this Mac: $(date)"; }
# mac_clock "YYYY-MM-DD HH:MM:SS": it's then, in Manila.
mac_clock() { sudo date -u "$(TZ=Asia/Manila date -j -f "%Y-%m-%d %H:%M:%S" "$1" +%s | xargs -I{} date -u -r {} +%m%d%H%M%Y.%S)"; }
# read_events: what Listy read last, a line for each of the robots' exams: title, when it starts, and what it goes by.
read_events() {
    python3 - "$DATA/sources-cache.json" <<'P'
import json, sys
for e in sorted(json.load(open(sys.argv[1]))["dated"], key=lambda e: (e["title"], str(e["start"]))):
    if "exam" in e["title"].lower() or "midterm" in e["title"].lower(): print(e["title"], e["start"], e["id"][-10:], e.get("allDay"))
P
}
ticks() { python3 -c 'import json,sys; print(sorted(t["id"] for t in json.load(open(sys.argv[1]))))' "$DATA/completed.json"; }
manila() { TZ=Asia/Manila date "$@"; }
steady() { python3 -c "import time; print(int(time.monotonic()))"; }   # (Goes on, whatever the clock says.)
really="$(date -u +%s)"; from="$(steady)"
sudo systemsetup -setusingnetworktime off 2>&1 | head -1
was_zone="$(readlink /etc/localtime | sed 's|.*zoneinfo/||')"
mac_zone Asia/Manila

make_real; wipe; calendars make; calendars travel; answer "$ID" yes
real; paste_invite "$(invite 60)"; sleep 2; hand press "Skip the setup"; sleep 1.5
try 128 "a new Listy is on this Mac's time" saved timeZoneID Asia/Manila
if [ "$(setting appleEnabled)" != true ]; then hand menu Go Connections; sleep 1.2; hand press --role checkbox "Show calendar events"; sleep 2; fi
hand key cmd+1; sleep 0.8
new_task "Robot essay tomorrow 3pm"
new_task "Robot log every day 8pm"
hand key cmd+2; sleep 1; shot travel-before
try 30 "an exam from the calendar is a ticket" there "~Midterm robots" 8
try 30 "one is finished" hand press --by "~Weekly exam robots" --role button "Done"
sleep 3; hand key cmd+r; sleep 3
before="$(read_events)"; done_before="$(ticks)"; echo "$before"; echo "$done_before"
try 30 "it's kept" has "$done_before" "apple:"

for zone in America/Los_Angeles Pacific/Auckland Pacific/Honolulu; do
    mac_zone "$zone"
    hand key cmd+r; sleep 3
    try 128 "landed in ${zone#*/}: every exam is at its own time" is "$(read_events)" "$before"
    try 128 "what's finished stays finished" is "$(ticks)" "$done_before"
    hand key cmd+3; sleep 1; shot "travel-${zone#*/}"
    try 128 "the calendar says whose times they are" there "Times in Manila" 3
    hand key cmd+2; sleep 0.6
done
# Opened again over there.
real; hand key cmd+r; sleep 3
try 128 "and opened again there" is "$(read_events)" "$before"
mac_zone Asia/Manila

# What changes in the calendar while Listy is open.
hand key cmd+2; sleep 1
calendars later
sleep 6; after="$(read_events)"; echo "$after"
try 126 "an exam that moved has moved, by itself" test "$(echo "$after" | grep Midterm)" != "$(echo "$before" | grep Midterm)"
calendars drop
try 126 "one that's deleted goes, by itself" gone "~Final exam robots" 12
try 126 "what's finished is still finished" is "$(ticks)" "$done_before"

# The last night of the month, with each page open as it turns.
quit; mac_clock "$(manila -v+1m -v1d -v-1d +%Y-%m-%d) 23:57:40"; notice
echo "now it's $(date)"
calendars travel
# (No pictures before the last one: a month on, macOS asks again whether this may look at the screen, over everything.)
real; hand key cmd+1; sleep 2
today="$(manila "+%A, %B %-d")"
try 50 "Today says $today" there "$today"
new_task "Robot breakfast tomorrow 8am"
hand menu Go "Exam Prep"; sleep 1.5
hand press --role button "~Final exam robots"; sleep 1
try 65 "Exam Prep counts the days" there "~in 3 days"
while [ "$(manila +%H)" = 23 ]; do sleep 2; done
sleep 80
echo "now it's $(date)"
try 65 "past midnight it's a day less, with the page still open" there "~in 2 days" 5
hand key cmd+1; sleep 1.5
tomorrow="$(manila "+%A, %B %-d")"
try 50 "Today says $tomorrow" there "$tomorrow"
try 50 "what was for tomorrow is for today" there "~Robot breakfast"
hand key cmd+3; sleep 1; hand names "~ – " --role heading; shot night-calendar
quit
sudo date -u "$(date -u -r $((really + $(steady) - from)) +%m%d%H%M%Y.%S)"
sudo systemsetup -setusingnetworktime on 2>&1 | head -1
mac_zone "${was_zone:-GMT}"
offline
