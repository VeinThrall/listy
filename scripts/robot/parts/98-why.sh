# (Only to look: what happens to a new note.)
start --demo-page today
hand show "Sticky notes"; sleep 0.5
look() { echo "-- $1"; hand names "~Task note" | tr '\n' ';' | cut -c1-900; echo; hand tree | grep -E "TextArea|New note|Keep it|Window" | cut -c1-120 | head; echo "in front: $(osascript -e 'path to frontmost application as text' 2>&1 | tail -c 40)"; tail -4 "$EVENTS"; }
look before
WHY=1 hand press "New note (it's a task too)"; look "pressed, right after"; shot new-0
sleep 1.5; look "1.5 s later"
hand type "First one"; sleep 0.4; look typed; shot new-2
hand click "Sticky notes" 152 70; sleep 0.8; look "clicked on the board"
WHY=1 hand press "New note (it's a task too)"; look "pressed again, the window has the keyboard"; shot new-3
sleep 0.6; hand type "Second one"; sleep 0.4; look typed; shot new-4
hand click "Sticky notes" 300 20; sleep 0.8; look "clicked away"
hand hover "New note (it's a task too)"; sleep 0.5
WHY=1 hand press "New note (it's a task too)"; look "pressed under the pointer"; shot new-5
sleep 0.6; hand type "Third one"; sleep 0.4; look typed
hand click "Sticky notes" 300 20; sleep 0.8; look "clicked away"
