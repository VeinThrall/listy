# The rail on the desktop.
. "$HERE/desk.sh"
r="Listy rail"
desk --demo-desk --demo-desk-view rail
shot rail
from="$(win "$r")"
try 91 "the rail is dragged by its bar" hand drag "Drag to move the rail" -120 -250 0.9
sleep 1
try 91 "and stays" near "$(moved "$from" -120 -250)" "$(win "$r")" 4
read -r -a b <<< "$(hand find "Drag to move the rail")"
x=$((b[0] + b[2] / 2)); y=$((b[1] + b[3] / 2))
hand dragat $x $y $x 4 0.9
try 91 "let go behind the menu bar, it comes back" event "rail back in reach"
sleep 0.8
read -r -a f <<< "$(win "$r")"
# (How high the menu bar is depends on the macOS. The first 8 points of the rail's window are above the bar you catch it by.)
bar="$(osascript -l JavaScript -e 'ObjC.import("AppKit"); var s = $.NSScreen.mainScreen; Math.round(s.frame.size.height - s.visibleFrame.size.height - s.visibleFrame.origin.y)' 2>/dev/null)"
case "$bar" in ''|*[!0-9]*) bar=25 ;; esac
try 91 "below it (${f[1]:-}, and the menu bar ends at $bar)" test "${f[1]:-0}" -ge "$((bar - 8))"
read -r -a b <<< "$(hand find "Drag to move the rail")"; x=$((b[0] + b[2] / 2)); y=$((b[1] + b[3] / 2))
hand dragat $x $y $x 1075 1; sleep 1.2
read -r -a f <<< "$(win "$r")"
try 91 "behind the Dock, it can still be caught (${f[1]:-})" between 500 "${f[1]:-0}" 1040
shot rail-low
read -r -a b <<< "$(hand find "Drag to move the rail")"; x=$((b[0] + b[2] / 2)); y=$((b[1] + b[3] / 2))
hand dragat $x $y $x 420 0.9; sleep 1
try 91 "and pulled up again" test "$(win "$r" | cut -d' ' -f2)" -lt 460

width() { win "$r" | cut -d' ' -f3; }
w0="$(width)"
try 92 "the right end is pushed in" hand drag "Right end of the rail" -300 0 0.8
sleep 0.8; w1="$(width)"
try 92 "it's shorter ($w0, now $w1)" test "$w1" -lt "$w0"
try 92 "and pulled out" hand drag "Right end of the rail" 300 0 0.8
sleep 0.8
try 92 "as long as before" is "$(width)" "$w0"
try 92 "the left end" hand drag "Left end of the rail" 280 0 0.8
sleep 0.8
try 92 "shorter again" test "$(width)" -lt "$w0"
try 92 "a double-click" hand double "Right end of the rail"
sleep 1; w2="$(width)"; shot rail-wide
try 92 "the whole screen ($w2)" test "$w2" -gt 1850
try 92 "another" hand double "Right end of the rail"
sleep 1
try 92 "and back ($(width))" test "$(width)" -lt 1600

desk --demo-desk --demo-desk-view rail
rails() { grep -oE "rails: [0-9]+" "$EVENTS" | tail -1 | tr -dc 0-9; }
hand drag "Drag to move the rail" 0 -420 0.8; sleep 0.8
try 93 "the cord is pulled" hand drag "Number of rails" 0 70 0.6
try 93 "two rails" event "rails: 2"
sleep 0.8
bars() { hand tree | grep -c "Left end of the rail"; }
try 93 "another look" on "$r" "Drag to move the rail" "On your desktop" "Rail look" "Chef's board"
sleep 1.2; shot rail-two-board
try 93 "still two rails" is "$(bars)" 2
try 93 "and back" on "$r" "Drag to move the rail" "On your desktop" "Rail look" "Kitchen"
sleep 1.2
try 93 "still two" is "$(bars)" 2
try 93 "again" hand drag "Number of rails" 0 70 0.6
try 93 "three" event "rails: 3"
sleep 0.8; shot rail-three
try 93 "again" hand drag "Number of rails" 0 70 0.6
sleep 0.8
try 93 "four, or as many as fit ($(rails))" test "$(rails)" -ge 3
sleep 0.8
try 93 "pushed up" hand drag "Number of rails" 0 -40 0.6
sleep 0.8; hand value "Number of rails"
hand click "Number of rails"; sleep 0.9; hand click "Number of rails"; sleep 0.9
try 93 "a click on the last one: back to one" event "rails: 1"
sleep 0.6; shot rail-one
try 93 "Another rail, in the menu" hand right "Drag to move the rail"
sleep 0.7; hand tree | grep MenuItem | head; hand choose "Another rail"; sleep 0.8
hand names "Number of rails"

# Two rails, and every box on them can be reached. (Some looks have taller tickets, and the free part of this screen ends at 990.
# Not higher up than that takes, either.)
lowest() { hand names --in "$r" --role button "Done" | sed -E 's/^[^0-9]*([0-9-]+),([0-9-]+) ([0-9]+)x([0-9]+).*/\2 \4/' | awk '$1 + $2 > m { m = $1 + $2 } END { print m + 0 }'; }
for look in kitchen cafe tiles pastry evening; do
    desk --demo-desk --demo-desk-view rail --demo-rails 2 --demo-rail-look "$look"
    low="$(lowest)"; grep "rail up by" "$EVENTS"
    try 93 "$look: every box on two rails shows (the lowest ends at $low)" between 860 "$low" 991
    shot "rail-two-$look"
done
desk --demo-desk --demo-desk-view rail
hand drag "Number of rails" 0 70 0.6; sleep 2; low="$(lowest)"; grep "rail up by" "$EVENTS"
try 93 "so does every box on one you've just hung (the lowest ends at $low)" between 860 "$low" 991
on "$r" "Drag to move the rail" "On your desktop" "Rail look" "Evening café"
# (It's drawn anew in the other look first, and these Macs are slow at that.)
for _ in $(seq 1 16); do sleep 0.5; low="$(lowest)"; [ "$low" -gt 0 ] && [ "$low" -lt 991 ] && break; done
sleep 1.5; low="$(lowest)"; grep "rail up by" "$EVENTS"
try 93 "and with another look (the lowest ends at $low)" between 300 "$low" 991
hand drag "Drag to move the rail" 0 120 0.8; sleep 2.5; now="$(lowest)"
try 93 "put lower by hand, it stays there ($now)" test "$now" -gt "$((low + 100))"

desk --demo-desk --demo-desk-view rail --demo-rails 2
try 94 "More tickets" hand click "More tickets"
sleep 1.2
try 94 "they slide" event "rail: to ticket"
try 94 "and back" hand click "Back"
sleep 1

desk --demo-desk --demo-desk-view rail --demo-spike 3
try 95 "a ticket is ticked" hand click --by "~Business Case Analysis, due" --role button "Done"
sleep 0.3; shot rail-flying
try 95 "it lands on the spike" event "desk ticket spiked"
sleep 0.6
try 95 "five of seven" there "~5 of 7 done tickets"
try 95 "it's off the rail" is "$(hand count "~Business Case Analysis, due")" 0
try 95 "Undo" hand press --in "Listy: Undo" --role button "~Undo"
try 95 "it's back on the rail" there "~Business Case Analysis, due"
try 95 "and off the spike" there "~4 of 7 done tickets"

try 96 "a click on a ticket" hand click --in "$r" "Business Case Analysis"
try 96 "starts writing" event "ticket writing"
sleep 0.5; hand type "Ask about the appendix"; sleep 0.3; shot rail-writing; bare
try 96 "it's kept" there "Ask about the appendix"
open -a Finder; sleep 1
try 96 "with another app in front" is "$(hand front)" "Finder"
before="$(events "ticket writing")"
try 96 "one click on a ticket" hand click --in "$r" "Business Case Analysis"
sleep 1
try 96 "starts writing at once" is "$(events "ticket writing")" "$((before + 1))"
shot rail-first-click; hand key cmd+return; sleep 0.6
# (Its window would lie over the paper from here on.)
hand clickat 900 187; hand key cmd+w; sleep 1; shot rail-finder-closed
try 96 "the round + knob" hand click --in "$r" --role button "New task"
try 96 "a blank ticket" event "blank ticket"
sleep 0.8; hand type "Lab safety quiz tomorrow 9am"; sleep 0.4; shot rail-blank; hand key return; sleep 1
try 96 "the new task is on the rail" there "~Lab safety quiz"

i=0
for look in $(grep -A8 "^enum RailLook" Sources/Listy/RailLook.swift | grep -m1 -E "^ +case [a-z]" | sed 's/^ *case //; s/,//g'); do
    desk --demo-desk --demo-desk-view rail --demo-rail-look "$look"
    try 97 "the look “${look}” hangs" up "$r"
    shot "rail-look-$look"
done
