# The calendar.
start --demo-page calendar
shot calendar-week
first="$(hand names "~ – " --role heading | head -1)"
try 56 "the week has today's task" there "~Reflection Journal: Week 10"
try 57 "Forward" hand press "Forward"
sleep 0.6
try 57 "another week shows" test "$first" != "$(hand names "~ – " --role heading | head -1)"
try 57 "Today comes up" hand press --role button "Today"
sleep 0.6
try 57 "and goes back" is "$(hand names "~ – " --role heading | head -1)" "$first"
hand key cmd+right; sleep 0.6
try 57 "⌘→ too" test "$first" != "$(hand names "~ – " --role heading | head -1)"
hand key cmd+left; sleep 0.6
try 57 "and ⌘←" is "$(hand names "~ – " --role heading | head -1)" "$first"
try 56 "the month" hand press "Month"
sleep 1; shot calendar-month
try 56 "has the final exam" there "~Final Exam"
# (Going on, the same little boxes show other days.)
hand key cmd+right; sleep 0.8; shot calendar-month-next
month="$(hand names "~ 20" --role heading | grep -oE "[A-Z][a-z]+ 20[0-9]{2}" | head -1)"
try 58 "the next month (${month}) has its own days" there "~${month:0:3} 15, see its week"
try 58 "in whole weeks" is "$(($(hand names "~, see its week" | grep -cE "[0-9], see its week") % 7))" 0
hand key cmd+left; sleep 0.8; shot calendar-month-again
try 58 "and this month is as it was" there "~Final Exam"
hand key cmd+right cmd+right cmd+right cmd+right; sleep 1.2
try 58 "a month that's far away opens" alive
shot calendar-far
hand press --role button "Today"; sleep 0.8
try 60 "a click on an entry" hand press --role button "~Midterm Exam"
sleep 1; shot calendar-details
try 60 "opens its details" there "Close"
try 61 "it's finished there" hand press --role button "Done"
sleep 0.8; hand press "Close"; sleep 0.8
try 61 "and crossed out in the calendar" has "$(hand value "~Midterm Exam")" "Done"
try 59 "the filter" hand press "Sources on the calendar"
sleep 0.8; hand tree | grep MenuItem; shot calendar-filter
hand key esc; sleep 0.5
only() { hand press "Sources on the calendar" && sleep 0.8 && hand choose "$1" && sleep 0.8; }
try 59 "your own tasks are hidden" only "~Your"
shot calendar-filtered
