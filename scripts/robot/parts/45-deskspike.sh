# The spike on the desktop.
. "$HERE/desk.sh"
s="Listy spike"
desk --demo-desk --demo-desk-view rail --demo-spike 4
from="$(win "$s")"
try 98 "the spike is dragged by its base" hand drag "Drag the base to move the spike" -300 -500 0.9
sleep 0.8
try 98 "and stays" near "$(moved "$from" -300 -500)" "$(win "$s")" 10
try 98 "a ticket still lands on it" hand click --by "~Reflection Journal: Week 10, due" --role button "Done"
sleep 0.9; shot spike-landing
try 98 "six of seven" there "~6 of 7 done tickets"
sleep 3
# The seventh lights it, and one more is done while it burns.
hand click --by "~Business Case Analysis, due" --role button "Done"
event "desk ticket spiked"; sleep 2.6; shot spike-burning
# (About now the rail closes up over the free place, and for that moment a click doesn't count: Ticking.swift. So the click
# is repeated until the ticket is on its way.)
was="$(events "desk ticket spiked")"
for _ in 1 2 3; do
    hand click --by "~Quiz 4: Ratio Analysis, due" --role button "Done"
    for _ in 1 2 3 4 5 6 7 8; do [ "$(events "desk ticket spiked")" -gt "$was" ] && break 2; sleep 0.25; done
done
try 52 "the lighter burns the seven" event "spike burned"
sleep 2
try 52 "the one done meanwhile is on the spike" there "~1 of 7 done tickets"
shot spike-after
read -r -a b <<< "$(hand find "Drag the base to move the spike")"
try 53 "Burn now, in its menu" pick $((b[0] + b[2] / 2)) $((b[1] + b[3] / 2)) "Burn now"
sleep 5.5
try 53 "it's empty" there "~0 of 7 done tickets"
