# The desktop's paper as a whole: on and off, notes or rail or both, how many, and how the tape comes off.
. "$HERE/desk.sh"
desk --demo-desk --demo-desk-view notes --demo-desk-count 4 --demo-printer
try 84 "four calendar tasks and your own four are notes" is "$(papers "Listy note:")" 8
shot desk-notes
n="Listy note: Buy index cards"
before="$(win "$n")"
hand rightat 600 900; sleep 0.5; hand key esc
try 78 "right-click a note, On your desktop, Off" on "$n" "Buy index cards" "On your desktop" "Off"
try 78 "the notes go" away "~Listy note:"
try 78 "the printer stays" up "Listy receipt printer"
try 78 "and the printer's menu brings them back" pick 130 90 "On your desktop" "Sticky notes"
try 78 "the notes are up" up "$n"
sleep 1
try 78 "where they were" near "$before" "$(win "$n")"
try 78 "both: the rail comes" on "$n" "Buy index cards" "On your desktop" "Both"
try 78 "the rail is up" up "Listy rail"
try 78 "with the spike" up "Listy spike"
sleep 1
try 78 "and only your own are notes" is "$(papers "Listy note:")" 4
shot desk-both
hand drag --in "$n" "Buy index cards" -500 60 0.9; sleep 1
before="$(win "$n")"
try 85 "the notes as one list, from the menu" on "$n" "Buy index cards" "On your desktop" "Notes" "One list"
try 85 "the list is up" up "Listy list"
try 85 "the notes are gone" away "~Listy note:"
try 85 "and back" on "Listy list" "To do" "On your desktop" "Notes" "One each"
try 85 "the notes are up" up "$n"
sleep 1
try 85 "in their old places" near "$before" "$(win "$n")"
try 85 "and none exactly on another" is "$(hand windows | awk '/Listy note:/ { print $2, $3 }' | sort | uniq -d)" ""
try 78 "hide the printer" pick 130 90 "Hide"
try 78 "it's gone" away "Listy receipt printer"
quit

# The same in Settings.
start --demo-page today --demo-desk --demo-desk-view notes --demo-desk-count 4 --demo-settings look
sleep 2
hand tree | grep -v "Listy note" | tail -60; shot desk-settings
try 84 "“12” in Settings" hand press --in "Look" --role radiobutton "12"
sleep 1.2
now="$(papers "Listy note:")"
try 84 "more notes come up ($now)" test "$now" -gt 8
try 84 "and “4”" hand press --in "Look" --role radiobutton "4"
sleep 1.2
try 84 "four of them go" is "$(papers "Listy note:")" 8
try 80 "the tape comes off from the left" hand press --in "Look" --role radiobutton "From the left"
sleep 0.6; shot desk-tape
quit
