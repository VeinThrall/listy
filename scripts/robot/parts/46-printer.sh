# The receipt printer.
. "$HERE/desk.sh"
p="Listy receipt printer"
desk --demo-desk --demo-desk-view rail --demo-printer --demo-spike 2
f="What did you do?"
try 99 "a line with a time" hand click "$f"
hand type "Workout"; hand press --in "$p" --role button "1h"; hand click "$f"; hand key return
try 99 "prints" event "receipt line printed"
sleep 0.8
hand click "$f"; hand type "Coffee"; hand click "amount"; hand type "85.50"; hand key return; sleep 1
try 99 "a line with an amount is on the paper" there "~Coffee"
# (No click: the cursor is back in the words.)
hand type "Nap"; sleep 0.4
try 99 "the next words go in the words again" there "Nap"
hand press --in "$p" "Another length"; sleep 0.4
hand click "1h 30m"; hand type "banana"; hand key return; sleep 0.6
try 99 "a time that can't be read stays there" is "$(events "receipt line printed")" 2
hand key cmd+a; hand type "1h 15m"; hand key return; sleep 0.8
try 99 "and once it can, it prints" is "$(events "receipt line printed")" 3
shot printer-lines
try 100 "a task is ticked on the rail" hand click --by "~Business Case Analysis, due" --role button "Done"
try 100 "it prints itself" event "receipt task printed"
sleep 1.2
try 100 "once" is "$(events "receipt task printed")" 1
from="$(win "$p")"
try 101 "PRINT" hand press "PRINT"
sleep 3; hand tree | grep -A40 "receipt printer" | head -45; shot printer-totals
try 101 "the totals print" event "receipt printed"
try 101 "2h 15m in all" there "~2h 15m"
try 101 "85.50 spent" there "~85.50"

# (The paper hangs from the slot: 28 + 105 and 98 from the window's corner.)
read -r -a w <<< "$from"
x=$((w[0] + 121)); y=$((w[1] + 98 + 60))
hand dragat $x $y $((x + 420)) $((y + 240)) 1
try 102 "it's ripped off" event "ripped receipt"
try 102 "and carried whole" event "receipt carried whole"
sleep 1; shot printer-ripped
r="$(hand windows | grep -oE "Listy receipt [0-9]+" | head -1)"
try 102 "it lies on the desktop ($r)" test -n "$r"
try 102 "a new one can start" there "$f"
loose() { local a; read -r -a a <<< "$(win "$r")"; echo "$((a[0] + a[2] / 2)) $((a[1] + 150))"; }
read -r -a c <<< "$(loose)"
at="$(win "$r")"
hand dragat "${c[0]}" "${c[1]}" $((c[0] + 200)) $((c[1] - 60)) 0.8; sleep 1
try 102 "it can be put elsewhere" near "$(moved "$at" 200 -60)" "$(win "$r")" 6

read -r -a c <<< "$(loose)"
try 103 "Copy as text" pick "${c[0]}" "${c[1]}" "Copy as text"
try 103 "it's all in there" has "$(pbpaste)" "Coffee"
try 103 "Spike it" pick "${c[0]}" "${c[1]}" "Spike it"
try 103 "it's on the spike" event "receipt spiked"
try 103 "five of seven" there "~5 of 7 done tickets"
another() {
    hand click "$f"; hand type "$1"; hand key return; sleep 1
    pick $x $y "Rip it off"; sleep 1.2
    r="$(hand windows | grep -oE "Listy receipt [0-9]+" | head -1)"
    [ -n "$r" ] || { echo "nothing came loose" >&2; return 1; }
}
try 103 "Rip it off, in the paper's menu" another "Reading"
read -r -a c <<< "$(loose)"
try 103 "Burn it" pick "${c[0]}" "${c[1]}" "Burn it"
sleep 1.4; shot printer-burning
try 103 "it's burnt" event "receipt burned"
try 103 "and gone" away "$r"
another "Laundry"; read -r -a c <<< "$(loose)"
try 103 "Throw away" pick "${c[0]}" "${c[1]}" "Throw away"
try 103 "it's gone" away "$r"
another "Dishes"; read -r -a c <<< "$(loose)"; read -r -a s <<< "$(win "Listy spike")"
hand dragat "${c[0]}" "${c[1]}" $((s[0] + 100)) $((s[1] + 60)) 1.2
try 103 "let go over the spike, it's spiked" is "$(sleep 2; events "receipt spiked")" 2
from="$(win "$p")"
try 99 "the printer is moved" hand dragat $((w[0] + 60)) $((w[1] + 40)) $((w[0] + 260)) $((w[1] + 240)) 0.8
sleep 0.8
try 99 "and stays" near "$(moved "$from" 200 200)" "$(win "$p")" 4

# Pulled off quickly, it's in your hand, not beside it. (At first you pull 34 points that it only gives a little.)
read -r -a w <<< "$(win "$p")"; x=$((w[0] + 121)); y=$((w[1] + 98 + 60))
hand click "$f"; hand type "Quick"; hand key return; sleep 1; hand press "PRINT"; sleep 3
hand dragat $x $y $((x + 300)) $((y + 260)) 0.04; sleep 1; shot printer-quick
r="$(hand windows | grep -oE "Listy receipt [0-9]+" | head -1)"
read -r -a c <<< "$(win "$r")"
try 102 "pulled off quickly, it's in your hand" near "$((x + 12 + 300 - 29)) 0" "$((c[0] + c[2] / 2)) 0" 24
