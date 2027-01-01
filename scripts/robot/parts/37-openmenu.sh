# A menu that's open as the minute turns: everything that says how long there's left is drawn again then, and what you pick still counts.
start --demo-page today; sleep 1
RANGE="~Change how far ahead this counts"
turn() { sleep 66; }   # (Listy's own minute is a minute and up to eight seconds.)
pick() { hand press "$RANGE" --role menubutton && sleep 1 && "${2:-true}" && hand choose "$1" && there "~$1" 3 --role menubutton; }
for i in 1 2 3; do
    try 19 "two weeks, picked at once ($i)" pick "These 2 weeks"; sleep 0.6
    try 19 "the whole term, picked at once ($i)" pick "This term"; sleep 0.6
    try 19 "this week, picked at once ($i)" pick "This week"; sleep 0.6
done
try 19 "two weeks, with the menu open for over a minute" pick "These 2 weeks" turn; sleep 0.6
try 19 "the whole term, with the menu open for over a minute" pick "This term" turn; sleep 0.6
try 19 "this week, with the menu open for over a minute" pick "This week" turn
hand key cmd+2; sleep 1
slow() { hand press --by "~Reflection Journal" --role menubutton "More" && sleep 0.7 && turn && hand choose "Not for me" && sleep 1; }
try 30 "a ticket's menu, open for over a minute" slow
try 30 "and it is gone from the page" gone "~Reflection Journal" 4 --in "Tasks"
# The same in a menu that opens from another one. (That one closed under the pointer on the desktop's paper: 44-deskpicks.sh.)
hold() { hand press --by "~Business Case Analysis" --role menubutton "More" && sleep 0.7 && hand --pause 66 choose "Hold until" "~Tomorrow" && sleep 1; }
try 30 "a ticket's Hold until, open for over a minute" hold
try 30 "and it is gone from the page" gone "~Business Case Analysis" 4 --in "Tasks"
# bluer: how much more blue than red there is in that note, or 0 without a picture. (Without pointing at it.)
bluer() {
    local f; read -r -a f <<< "$(hand find "Task note: $1")"; [ "${#f[@]}" -eq 4 ] || { echo 0; return; }
    hand hoverat 20 500; sleep 0.6; rm -f "${WORK:?}/note.png" "${WORK:?}/note.bmp"
    screencapture -x -R "$((f[0] + 20)),$((f[1] + 30)),$((f[2] - 40)),$((f[3] - 60))" "$WORK/note.png"
    sips -z 1 1 -s format bmp "$WORK/note.png" --out "$WORK/note.bmp" > /dev/null 2>&1
    local p; p="$(tail -c 4 "$WORK/note.bmp" 2>/dev/null | xxd -p)"; [ "${#p}" -eq 8 ] || { echo 0; return; }; echo "$((16#${p:0:2} - 16#${p:4:2}))"
}
hand key cmd+1; sleep 1
was="$(bluer "Email Ms. Reyes")"
color() { hand right "Task note: Email Ms. Reyes" && sleep 0.7 && hand --pause 66 choose "Color" "Blue" && sleep 1; }
try 20 "a note's color, its menu open for over a minute" color
now="$(bluer "Email Ms. Reyes")"; shot openmenu-color
try 20 "and the note is blue ($was, now $now)" test "$now" -gt $((was + 20))
