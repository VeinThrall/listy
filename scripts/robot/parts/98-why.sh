# (Only to look: what happens to a new note.)
start --demo-page today
hand show "Sticky notes"; sleep 0.5
look() { echo "-- $1"; hand names "~Task note" | tr '\n' ';'; echo; hand tree | grep -E "TextArea|New note|Keep it" | head; }
look before
hand press "New note (it's a task too)"; look "right after"; shot new-0
sleep 0.4; look "0.4 later"; shot new-1
sleep 0.6; look "1 s later"
hand type "Return the lab keys"; sleep 0.4; look typed; shot new-2
hand click "Sticky notes" 152 70; sleep 0.8; look clicked
# The same with a real click on the button.
hand click "New note (it's a task too)"; look "clicked it"; shot new-3
sleep 0.6; look "0.6 later"; hand type "Second one"; sleep 0.4; look typed; shot new-4
hand click "Sticky notes" 300 20; sleep 0.8; look away; shot new-5
grep -n "" "$EVENTS" | tail -20
