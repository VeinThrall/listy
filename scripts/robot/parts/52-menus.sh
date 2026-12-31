# Every menu, with its keys.
start --demo-page today
hand menuhas | tee "$OUT/menus.txt"
page() { sleep 0.9; hand tree | grep -m1 'Window/StandardWindow' ; }
i=1
for name in "Tasks" "Calendar" "Exam Prep" "Report"; do
    i=$((i + 1)); hand key "cmd+$i"
    try 115 "⌘$i opens $name" has "$(page)" "$name"
done
hand key cmd+1; sleep 0.8
for item in "Refresh" "New Note on Your Desktop" "New Task"; do
    try 115 "File, $item" hand menu File "$item"; sleep 1
done
hand key esc; sleep 0.6
try 115 "Go, Connections" hand menu Go "Connections"
sleep 0.8
try 115 "Kitchen, Focus Timer" hand menu Kitchen "Focus Timer"
sleep 1; hand key esc; sleep 0.6
try 115 "Kitchen, Burn the Done Tickets" hand menu Kitchen "Burn the Done Tickets"
try 115 "it burns" event "spike burned"
try 115 "About Listy" hand menu Listy "About Listy"
sleep 1; shot about
try 115 "is there" there "~CC BY"
hand key cmd+w
hand key cmd+comma 2>/dev/null; hand key "cmd+,"; sleep 1.5
try 115 "⌘, opens Settings" there "General"
shot settings
# Closing the window leaves it running, and opening it again brings the same one back.
hand key cmd+w; sleep 0.5; hand key cmd+w; sleep 1
try 8 "it keeps running with the window closed" alive
open "$APP"; sleep 2
try 8 "opening it again starts no second one" is "$(pgrep -x Listy | wc -l | tr -d ' ')" 1
# Where it stands while macOS fills in the Apple menu, which has kept it from answering here: Listy or macOS?
hand menuhas Apple > /dev/null 2>&1 & asked=$!
sleep 6; sample "$PID" 1 -mayDie 2>/dev/null | grep -A45 "Call graph" | cut -c1-150
kill "$asked" 2>/dev/null; wait "$asked" 2>/dev/null
kill -9 "$PID" 2>/dev/null; PID=""
