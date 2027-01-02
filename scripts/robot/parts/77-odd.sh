# A calendar with 1,500 events and the strangest names, and its calendar deleted while Listy is open.
. "$HERE/real.sh"
make_real; wipe; calendars make > /dev/null
swiftc -O "$HERE/odd.swift" -o "$WORK/odd" || exit 1
odd() { local app="$WORK/Odd.app"; [ -d "$app" ] || { cp -R "$MAKER" "$app"; cp "$WORK/odd" "$app/Contents/MacOS/maker"
        plutil -replace CFBundleIdentifier -string local.robot.odd "$app/Contents/Info.plist"; codesign --force --sign - "$app"; answer local.robot.odd yes; }
    rm -f "$WORK/odd.txt"; open -n "$app" --args "$WORK/odd.txt" "$1"; for _ in $(seq 1 120); do [ -f "$WORK/odd.txt" ] && break; sleep 0.5; done; cat "$WORK/odd.txt"; }
made="$(odd make)"; echo "$made"
try 145 "1,500 events are made" has "$made" made
answer "$ID" yes
real; paste_invite "$(invite 30)"; there "Skip the setup"; hand press "Skip the setup"; sleep 1.5
hand menu Go Connections; sleep 1.2
[ "$(setting appleEnabled)" = true ] || hand press --role checkbox "Show calendar events"
sleep 3
try 145 "it answers with 1,500 events" frozen 5
shot odd-connections; hand press "Options"; sleep 1; shot odd-options
for p in "1:today" "2:tasks" "3:calendar" "4:prep" "5:report"; do
    hand key "cmd+${p%%:*}"; sleep 2; try 145 "the page ${p#*:} opens" frozen 5; shot "odd-${p#*:}"
done
hand key cmd+3; sleep 1; hand press --role radiobutton "Month"; sleep 2; shot odd-month
try 145 "a whole month" frozen 5
hand press --role radiobutton "Week"; sleep 1
# (It's six hours from now, and the one that takes no time nine: late on a Saturday that's next week.)
next() { there "$1" 2 > /dev/null 2>&1 || { hand press --role button "Forward"; sleep 2; }; }
next "~Robot first line"
try 122 "a name on two lines is there" there "~Robot first line"
hand press --role button "~Robot first line"; sleep 1; shot odd-details; hand key esc; sleep 0.5
next "~Robot no time at all"
try 122 "one that takes no time" there "~Robot no time at all"
try 122 "one of two months" there "~Robot two months"
quit; real
try 145 "opened again, it answers" frozen 5
hand key cmd+2; sleep 2; shot odd-again
odd gone; sleep 6; hand key cmd+3; sleep 1
try 126 "its calendar deleted, its events go by themselves" gone "~Lecture" 10
try 126 "the other's stay" there "~Quiz 7"
try 126 "and it keeps running" alive
offline
