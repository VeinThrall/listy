# The bar's own menu, before and after you've written on a ticket. (On macOS 27 a right-click there did nothing any more after that.)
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
try 96 "a click on a ticket" hand click --in "$r" "Business Case Analysis"
try 96 "starts writing" event "ticket writing"
sleep 0.6; hand type "Ask about the appendix"; sleep 0.4
opens "right-click on the bar while you're writing"
hand click --in "$r" "~Keep it" 2>/dev/null; sleep 1; shot railmenu-written
opens "right-click on the bar after writing"
sleep 5
opens "and a while later"
hand drag "Drag to move the rail" 0 40 0.5; sleep 1
opens "and after moving it"
open -a Finder; sleep 1.2
opens "and with another app in front"
