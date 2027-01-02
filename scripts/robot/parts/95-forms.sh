# A form open in Listy's window, a date in it, and full screen: what the keys do there.
field="What do you need to do?"
titled() { hand tree | grep -m1 'Window/StandardWindow'; }
start --demo-page orders
# fills: Listy's window is as wide as the screen, within a few seconds.
fills() { for _ in $(seq 1 20); do hand windows | awk '$1 == 0 && $2 == 0 && $4 >= 1000 {found = 1} END {exit !found}' && return 0; sleep 0.5; done; hand windows | head -5 >&2; return 1; }

# Return in the date. (macOS 27 opens its little calendar with it.)
hand key cmd+n; sleep 1.2; hand type "Robot dated line"; sleep 0.5
hand click --role datetimearea "Due"; sleep 0.8; shot forms-date
hand key esc; sleep 0.8
there "$field" 1 2>/dev/null || { echo "(the first Esc closed the form: no little calendar here)"; hand key cmd+n; sleep 1.2; hand type "Robot dated line"; sleep 0.5; }
for _ in 1 2 3 4 5; do has "$(hand focused)" DateTimeArea 2>/dev/null && break; hand key tab; sleep 0.3; done
say "     (the keyboard is in: $(hand focused))"
hand key return; sleep 1.5; shot forms-date-return
try 26 "Return in a new task's date adds it" gone "$field" 3
try 26 "and it's on the list" there "~Robot dated line"

# A click on the word, not the little arrow in front of it.
hand key cmd+n; sleep 1.2; hand type "Robot more line"; sleep 0.5
read -r x y w h <<< "$(hand find "More" --role disclosuretriangle)"; echo "(the arrow: $x $y $w $h)"
hand clickat $((x + 34)) $((y + h / 2)); sleep 1; shot forms-more
try 29 "a click on the word More opens it" there "All day"
hand key esc; sleep 1

# The keys for pages, with a form open.
hand key cmd+n; sleep 1.2; was="$(titled)"; hand key cmd+3; sleep 1
try 26 "⌘3 with a form open: the page behind it stays" is "$(titled)" "$was"
try 26 "and so does the form" there "$field"
hand key esc; sleep 1; hand key cmd+3; sleep 1
try 50 "without it, ⌘3 opens the calendar" has "$(titled)" "Calendar"

# Full screen: Esc is for what's open, and only then for the window.
hand key cmd+2; sleep 1; titled; hand menu View "Enter Full Screen" || hand key ctrl+cmd+f
try 50 "Listy fills the screen" fills
sleep 2; titled; hand windows | head -8
large="$(titled)"; shot forms-full
try 55 "in full screen the tasks' pictures open" hand press "How your tasks look"
sleep 1.2; hand windows | head -8; shot forms-full-panel; hand key esc; sleep 3
try 55 "Esc closes them" gone "On the desktop"
try 55 "and Listy still fills the screen" is "$(titled)" "$large"
hand key cmd+n; sleep 1.5; hand key esc; sleep 2
try 26 "a new task there: Esc closes only that" gone "$field"
try 26 "and Listy fills the screen" is "$(titled)" "$large"
hand menu View "Exit Full Screen" || hand key ctrl+cmd+f
sleep 4; shot forms-full-left

# The arrow keys are for the symbols at the side only after a click there.
hand key cmd+4; sleep 1.2; was="$(titled)"
hand click "~Final Exam"; sleep 0.8; hand key down; sleep 0.8; shot forms-arrow
try 50 "a click on an exam, then Down: still Exam Prep" is "$(titled)" "$was"
hand click --role button "Tasks"; sleep 1; hand key down; sleep 0.8
try 50 "a click on a page's symbol, then Down: the next page" has "$(titled)" "Calendar"

# Half a task on Today's line, and another page in between.
hand key cmd+1; sleep 1.2; hand click --role textfield "New task"; hand type "Robot half a"; sleep 0.4
hand key cmd+2; sleep 1.2; hand key cmd+1; sleep 1.2; shot forms-half
try 25 "half a task is still on Today's line" has "$(hand tree | grep TextField)" "Robot half a"

# A small window: a new note on the board comes into view.
read -r x y w h <<< "$(hand windows | awk '$1 == 0 && $4 > 600 {print $2, $3, $4, $5; exit}')"
hand dragat $((x + w - 2)) $((y + h - 2)) $((x + 700)) $((y + 500)) 1; sleep 1; hand windows | head -4
hand show "Sticky notes"; sleep 0.5; hand press "New note (it's a task too)"; sleep 1; hand type "Robot low note"; sleep 0.5; shot forms-note
hand key cmd+return; sleep 1

# A new ticket on the desktop's rail: a click elsewhere puts it away, and what's on it is kept.
start --demo-page orders --demo-desk --demo-desk-view rail; sleep 1
behind() { ! hand windows | awk '$1 > 0' | grep -q "Listy rail"; }
hand key cmd+shift+n; sleep 1.5; hand windows | head -5; hand type "Robot rail words"; sleep 0.5; shot forms-ticket
try 61 "⌘⇧N: the rail is in front while you write" test "$(hand windows | awk '$1 > 0' | grep -c "Listy rail")" -eq 1
read -r x y w h <<< "$(hand windows | awk '$1 == 0 && $4 > 600 {print $2, $3, $4, $5; exit}')"
hand clickat $((x + w / 2)) $((y + 20)); sleep 1.5; shot forms-ticket-away
try 61 "a click on Listy's window puts the ticket away" behind
try 61 "what was on it is on the list" there "~Robot rail words"
hand key cmd+shift+n; sleep 1.5; hand type "Robot rail again"; sleep 0.4; hand key return; sleep 1.2
try 61 "and the next one takes the keyboard" there "~Robot rail again"
try 61 "then the rail is behind again" behind

# Quitting: a task's details, or a form with nothing in it, don't keep Listy. Words you've typed do.
gone_by_itself() { for _ in $(seq 1 20); do kill -0 "$PID" 2>/dev/null || { PID=""; return 0; }; sleep 0.5; done; echo "it's still running" >&2; return 1; }
hand key cmd+n; sleep 1.2; hand type "Robot unsaved"; sleep 0.5; hand key cmd+q; sleep 3
try 26 "⌘Q with a typed task: Listy stays" alive
try 26 "and so do the words" there "$field"
hand key esc; sleep 1; hand key cmd+n; sleep 1.2; hand key cmd+q
try 26 "⌘Q with an empty form: Listy quits" gone_by_itself
start --demo-page orders
menu "Email Ms. Reyes" "Details" && there "Close"
hand click "Add a step"; sleep 0.5; hand type "Robot last step"; sleep 0.4; shot forms-step; hand key cmd+q
try 47 "⌘Q with a task's details open: Listy quits" gone_by_itself
try 47 "and keeps the step that was half typed" grep -rqs "Robot last step" "${TMPDIR:-/tmp}" --include "*.json"
