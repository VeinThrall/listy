# "Close All" in the File menu closes Listy's windows, like closing them one by one: Listy itself stays in the menu bar with
# your paper, unless you've switched that off.
start --demo-page today --demo-desk --demo-desk-view both
rail="Listy rail"
try 8 "Close All" hand menu File "Close All"; sleep 2
try 8 "Listy keeps running" alive
try 8 "and your paper is still there" there "$rail" 2
hand windows | cut -c1-120
