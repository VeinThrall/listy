# The focus timer.
start --demo-page today
hand key cmd+k; sleep 1.2; shot timer
try 71 "⌘K opens it" there "Time left"
for m in 25 90 50; do
    hand press "$m minutes"; sleep 0.4
    shows="$m:00"; [ "$m" = 90 ] && shows="1:30:00"
    try 71 "$m minutes" there "$shows"
done
try 74 "5 minutes less" hand press "5 minutes less"
try 74 "it's 45 now" there "45:00"
try 74 "5 minutes more" hand press "5 minutes more"
try 72 "pick a ticket" hand press "~Ticket: "
sleep 0.8; shot timer-picker
hand key esc; sleep 0.8
try 72 "esc closes that list" gone "No ticket, just focus"
try 72 "and not the timer" there "Time left"
try 72 "it opens again" hand press "~Ticket: "
sleep 0.8
try 72 "one without a due date" hand press --role button "~Print NSTP waiver"
sleep 0.8
try 72 "it's on that one" there "~Ticket: Print NSTP waiver"
try 71 "Start" hand press "Start"
sleep 2.5
try 71 "it counts down" there "~49:5"
try 74 "Pause" hand press "Pause"
try 74 "it says so" there "PAUSED"
try 74 "Resume" hand press "Resume"
try 74 "5 more minutes" hand press "5 more minutes"
sleep 0.6
try 74 "54 left" there "~54:"
try 76 "Back" hand press "~Back"
sleep 1
try 76 "it keeps going, in the toolbar" there "~54:"
clock() { hand tree | grep -oE "Button .*“5[0-9]:[0-9]{2}”" | head -1; }
was="$(clock)"; sleep 2.2
try 76 "second by second" test -n "$was" -a "$(clock)" != "$was"
hand key cmd+w; sleep 1.5
try 71 "and in the menu bar" has "$(hand tree | grep MenuExtra)" "focus timer"
was="$(hand tree | grep MenuExtra)"; sleep 2.2
try 71 "second by second there too" hasnt "$(hand tree | grep MenuExtra)" "$was"
shot timer-menubar
hand status; sleep 1.2
try 114 "the timer is on the menu bar's ticket" there "Stop, and keep the minutes so far"
# (A real click: only that lets Listy come in front of the app you were in.)
hand click "Open Listy"; sleep 2
try 76 "the window comes back" there "Pages"
try 76 "and it's in front" is "$(hand front)" "Listy"
hand key cmd+2; sleep 1
try 73 "the task it's on is ticked" hand press --by "~Print NSTP waiver" --role button "Done"
sleep 3.5
try 73 "and the timer lets go" hasnt "$(hand tree | grep MenuExtra)" "focus timer"
