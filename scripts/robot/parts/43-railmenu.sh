# The bar's own menu, before and after you've written on a ticket, and after a ticket's "···" menu. (On macOS 27 a right-click on the
# bar did nothing any more once that had been open.)
. "$HERE/desk.sh"
r="Listy rail"
opens() {
    hand right "Drag to move the rail"; sleep 0.8
    try 93 "$1" has "$(hand tree | grep MenuItem)" "Another rail"
    hand key esc; sleep 0.6
}
desk --demo-desk --demo-desk-view rail
opens "right-click on the bar: its menu"
opens "and again"
hand click --in "$r" --role menubutton "More"; sleep 1; shot railmenu-more
try 97 "a ticket's menu" has "$(hand tree | grep MenuItem)" "Hold until"
hand key esc; sleep 0.8
opens "right-click on the bar after that menu"
opens "and again after that"
hand control "Drag to move the rail"; sleep 0.8
try 93 "a click with Control held: its menu too" has "$(hand tree | grep MenuItem)" "Another rail"
hand key esc; sleep 0.6
# (VoiceOver asks for a menu in its own way. The asking only comes back once the menu has closed.)
hand act "Drag to move the rail" AXShowMenu 2> "$WORK/asked.txt" & asked=$!
sleep 1.5; shot railmenu-voiceover
try 93 "VoiceOver asks for it: its menu too" has "$(cat "$WORK/asked.txt"; hand tree | grep MenuItem)" "Another rail"
hand key esc; sleep 0.6; wait $asked
try 96 "a click on a ticket" hand click --in "$r" "Business Case Analysis"
try 96 "starts writing" event "ticket writing"
sleep 0.6; hand type "Ask about the appendix"; sleep 0.4
opens "right-click on the bar while you're writing"
hand click --in "$r" "~Keep it" 2>/dev/null; sleep 1; shot railmenu-written
try 96 "and what you wrote is kept" there "Ask about the appendix"
opens "right-click on the bar after writing"
sleep 5
opens "and a while later"
hand drag "Drag to move the rail" 0 40 0.5; sleep 1
opens "and after moving it"
open -a Finder; sleep 1.2
opens "and with another app in front"
