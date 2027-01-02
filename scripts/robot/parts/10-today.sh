# The Today page, with sample tasks.
data() { echo "$(getconf DARWIN_USER_TEMP_DIR)ListyDemo-$PID"; }
# What the numbers at the top say: "4 done", "9 to do", "1 missed".
tally() { hand value --role button "~ $1" 2>/dev/null | grep -oE "[0-9]+ $1" | head -1 | grep -oE '^[0-9]+'; }
# line WORDS: types them on the page's own line and presses Return.
line() { hand click --in "Today" "New task" --role textfield && hand type "$1" && sleep 0.6; }

start --demo-page today
shot today
try 15 "the next task is on the front ticket" there "~Reflection Journal: Week 10" 6 --role button
try 15 "today's and tomorrow's tasks are listed" there "~Business Case Analysis"
before="$(tally "to do")"
try 15 "the numbers are there (${before:-none} to do)" test -n "$before"

try 16 "a task typed on the line is understood" line "FDNACCT problem set tomorrow 5pm"
try 16 "it shows the course and the time" there "~5:00"
shot today-typing
hand key return
try 16 "it says it was added" there "Added"
try 16 "and it's on the page" there "~problem set"
# (The numbers count this week, which ends on Saturday: then tomorrow isn't in it. The sample tasks are in Manila's time.)
more=1; [ "$(TZ=Asia/Manila date +%u)" != 6 ] || more=0
try 16 "$more more to do this week" is "$(tally "to do")" "$((before + more))"
try 16 "Undo is offered" hand press "Undo"
try 16 "and takes it off again" gone "~problem set"

try 18 "a task for months from now" line "Thesis draft $(date -v+100d '+%B %d') 9am"
try 18 "says from when it's on your list" there "~On your list from"
hand key return; sleep 1
hand key cmd+3; sleep 1.5
hand press "Month"; sleep 0.5
for _ in 1 2 3; do hand key cmd+right; sleep 0.5; done; sleep 1
try 18 "and it's in the calendar already" there "~Thesis draft" 4
hand key cmd+1; sleep 1

try 17 "the next task is ticked" hand press --by "~Reflection Journal: Week 10" --role button "Done"
sleep 1.5
try 17 "the one after it comes up, with Undo" there "Undo"
shot today-ticked
try 47 "Undo brings it back" hand press "Undo"
try 47 "the first task is back on the front ticket" there "~Reflection Journal: Week 10"

range() { hand press "~Change how far ahead this counts" --role menubutton && sleep 1 && hand choose "$1" && there "~${1#\~}" 3 --role menubutton && sleep 0.6; }
week="$(tally "to do")"
try 19 "the numbers can be for two weeks" range "These 2 weeks"
two="$(tally "to do")"
try 19 "the whole term" range "This term"
term="$(tally "to do")"; shot today-term
try 19 "or this week" range "This week"
try 19 "and they change with it (to do: $week, $two, $term)" test "${two:-0}" -gt "${week:-0}" -a "${term:-0}" -ge "${two:-0}"

hand show "Quizzes & exams"; sleep 0.5; shot today-exams
try 24 "an exam's pack opens from Today" hand press --by "Quizzes & exams" --role button "~Quiz 4: Ratio Analysis"
sleep 1.5
try 24 "Exam Prep is on that exam" there "Save the prep sheet"
