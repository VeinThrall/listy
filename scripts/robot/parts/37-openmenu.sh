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
