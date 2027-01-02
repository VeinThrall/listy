# Listy's keys while something else is open: what you were typing stays, nothing opens twice, and Esc closes one thing at a time.
field="What do you need to do?"
start --demo-page today
hand key cmd+n; sleep 1.2; hand type "Robot keys line"; sleep 0.4
for k in cmd+n cmd+2 cmd+4 cmd+k cmd+r cmd+1; do
    hand key "$k"; sleep 1.2
    try 26 "New task is open, then $k: what you typed is still there" there "Robot keys line"
done
shot keys-over-newtask
hand key esc; sleep 1
try 26 "one Esc closes it" gone "Robot keys line"
try 26 "and it doesn't come up again" gone "$field"
hand key esc; sleep 0.8

# The timer's page, and a new task from there.
hand key cmd+k; sleep 1.2
try 71 "⌘K opens the timer" there "Time left"
hand key cmd+n; sleep 1.2
try 26 "⌘N works there too" there "$field"
hand key esc; sleep 1
try 26 "Esc closes the new task" gone "$field"
try 72 "and not the timer behind it" there "Time left"
hand key "cmd+,"; sleep 1.5; hand key esc; sleep 0.6; hand key cmd+w; sleep 1
try 72 "Settings opened and closed: the timer is still there" there "Time left"
hand key cmd+3; sleep 1
try 72 "⌘3 opens a page instead of it" gone "Time left"

# A panel beside a button, and other keys.
hand key cmd+2; sleep 1
try 55 "the tasks' pictures" hand press "How your tasks look"
sleep 1; hand key cmd+n; sleep 1.2
try 26 "⌘N with them open" there "$field"
shot keys-panel-newtask
hand type "Robot second line"; sleep 0.3; hand key esc; sleep 1
try 26 "Esc closes the new task first" gone "$field"
hand key esc; sleep 0.8
try 55 "and then the pictures" gone "On the desktop"
hand press "How your tasks look"; sleep 1; hand key cmd+1; sleep 1.2
try 55 "another page: they go with it" gone "On the desktop"
hand key cmd+2; sleep 1.2
try 55 "and stay away when you come back" gone "On the desktop"
hand press "How your tasks look"; sleep 1
try 55 "a second press opens them again" there "On the desktop"
hand press "How your tasks look"; sleep 1
try 55 "and one more closes them" gone "On the desktop"

# A due date, with keys only.
hand key cmd+1; sleep 1; hand show "Sticky notes"; sleep 0.5
hand right "Task note: Print NSTP waiver"; sleep 0.7; hand choose "Due…"; sleep 1.2
hand key up; sleep 0.4; hand key return; sleep 1
try 21 "Return keeps a due date and closes it" gone "No due date"
hand key cmd+2; sleep 1.2; hand names "~Print NSTP waiver"

# A task's details, and the keys behind them.
hand key cmd+2; sleep 1
try 47 "a task's details open" menu "Email Ms. Reyes" "Details"
try 47 "with a way to close them" there "Close"; shot keys-details
hand key cmd+k; sleep 1; hand key cmd+1; sleep 1
hand key esc; sleep 1
try 72 "details, ⌘K, ⌘1, Esc: no timer left over" gone "Time left"

# Put away and brought back. (Into the Dock takes any app 8 seconds on GitHub's Macs, and out of it again too.)
titled() { for _ in $(seq 1 40); do has "$(hand tree | grep -m1 'Window/StandardWindow')" "$1" 2>/dev/null && return 0; sleep 0.5; done; has "$(hand tree | grep -m1 'Window/StandardWindow')" "$1"; }
hand key cmd+4; sleep 1; hand key cmd+h; sleep 1.5
open "$APP"; sleep 2
try 8 "⌘H and back: still on Exam Prep" has "$(hand tree | grep -m1 'Window/StandardWindow')" "Exam Prep"
hand key cmd+m; sleep 9; open "$APP"
try 8 "⌘M and back" titled "Exam Prep"
sleep 2; hand key cmd+m; sleep 9; hand key cmd+k; sleep 2.5; shot keys-minimized
try 8 "⌘K brings it out of the Dock" there "Time left" 20
hand key esc; sleep 0.8
hand key cmd+n; sleep 1; hand key cmd+w; sleep 1
try 26 "⌘W with a new task open closes neither" there "$field"
hand key esc; sleep 0.8
# (With its window closed Listy isn't in front any more, and the keys go to the app that is.)
hand key cmd+w; sleep 1.5; open "$APP"
try 8 "⌘W, and Listy opened again" titled "Exam Prep"
sleep 1; hand key cmd+n; sleep 1.2
try 26 "⌘N works as before" there "$field"
hand key esc; sleep 0.8

# A page of Settings opens with the keyboard in none of its fields: what you type by mistake changes nothing.
start --demo-page today --demo-settings general
nofield() { local at; at="$(hand focused)"; echo "the keyboard is in $at" >&2; ! grep -qE "TextField|TextArea|Date|Time|Incrementor" <<< "$at"; }
hand key "cmd+,"; sleep 1.5
for page in General Reminders Stations General; do
    hand press --role button "$page"; sleep 1.2
    try 110 "$page: the keyboard is in no field" nofield
done
hand press --role button "Stations"; sleep 1.2
try 113 "a station's color" hand press "~Color: " --nth 1
sleep 0.8; hand click "RRGGBB"; hand key cmd+a; hand type "D0"; sleep 0.4; shot keys-hex; hand key esc
try 113 "Esc closes it" gone "RRGGBB"
sleep 0.5
try 113 "and the keyboard isn't in the station's name then" nofield
hand type "D0"; sleep 0.6; shot keys-hex-after
try 113 "and the station keeps its name" there "Exam"
# (In a field when you close the window: the next time it's in none.)
hand click --role textfield "Exam"; sleep 0.5; echo "     (clicked: $(hand focused))"
try 113 "a click puts the keyboard in a station's name" has "$(hand focused)" "TextField"
hand key cmd+w; sleep 1; hand key "cmd+,"; sleep 1.5
try 113 "closed and opened again: in none" nofield
osascript -e 'tell application "Finder" to activate' > /dev/null; sleep 1; open "$APP"; sleep 1.5
try 113 "and after another app" nofield
# (Opening Listy again brings its own window in front of Settings, which stays open.)
hand key "cmd+,"; sleep 1.5; hand key cmd+w; sleep 0.8; open "$APP"; sleep 1.5

# ⌘⇧N: a note on the desktop, and what you type goes there.
# (It hangs in front of Listy's window while you write on it, and behind it after that.)
front_one() { hand windows | grep -v " Item-0$" | head -1; }
hand key cmd+shift+n; sleep 2; hand windows | head -6
try 81 "⌘⇧N: the new note is in front" has "$(front_one)" "Listy note"
hand type "Robot desk line"; sleep 0.5; shot keys-newnote
hand key cmd+return; sleep 1.5; hand windows | head -6
try 81 "and hangs behind Listy's window again" test "$(hand windows | awk '/Listy note/ && $1 > 0' | wc -l)" -eq 0
hand key cmd+2; sleep 1.2
try 81 "where the keyboard is now" has "$(hand tree | grep -m1 'Window/StandardWindow')" "Tasks"
try 81 "⌘⇧N: what you type is a task" there "~Robot desk line"
try 8 "still running" alive
