# The spike: seven papers and the lighter burns them, or you do.
start --demo-page orders --demo-spike 5
try 52 "six on the spike" there "~6 of 7 done tickets"
try 52 "the seventh" hand press --by "~Business Case Analysis" --role button "Done"
sleep 7; shot spike-burnt
try 52 "the lighter burned them" event "spike burned"
try 52 "and the spike is empty" there "~0 of 7 done tickets"
hand press "~done: see them"; sleep 1
try 52 "the task is still done" there "~Business Case Analysis"
start --demo-page orders --demo-spike 3
try 53 "the flame" hand press "Burn the done tickets now"
sleep 6
try 53 "burns it early" event "spike burned"
