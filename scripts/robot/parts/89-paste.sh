# Pasted text instead of typed: several lines at once, a whole email by mistake, and nothing but spaces.
field="What do you need to do?"
paste() { printf '%b' "$1" | pbcopy; sleep 0.3; hand key cmd+v; sleep 0.6; }
# quick_enough WHAT SECONDS: Listy answers, and how long that took.
quick_enough() { local t=$SECONDS; hand names "~ " > /dev/null; why="$((SECONDS - t)) s"; [ $((SECONDS - t)) -le "$1" ] || { echo "it took $((SECONDS - t)) s" >&2; return 1; }; }
start --demo-page orders
hand key cmd+n; sleep 1.2; paste "Robot paste A\nsecond line friday 3pm"; shot paste-newtask
try 26 "two lines in New task" hand press --role button "Add"
sleep 1.2
try 26 "become one task, with both" there "~Robot paste A second line"

details() { menu "$1" "Details" && there "Close"; }
try 31 "a task's details" details "Buy index cards"
try 31 "Edit" hand press --role button "Edit"
sleep 1.4; hand click "$field"; hand key cmd+a; paste "Robot title\nin two lines"; shot paste-title
try 31 "two lines as its title" hand press --role button "Save"
sleep 1.2; hand names "~Robot title"; shot paste-title-after
try 31 "make a title of one" there "~Robot title in two lines"

try 33 "the details of another" details "Email Ms. Reyes"
hand click "Add a step"; sleep 0.4; paste "Robot step one\nRobot step two\n"; shot paste-steps; hand key return; sleep 0.8
hand names "~Robot step"; shot paste-steps-after
hand key esc; sleep 0.8

hand key cmd+n; sleep 1.2; paste "   \n\n   "; shot paste-spaces
try 26 "only spaces: nothing to add" hand key return
sleep 0.8
try 26 "so New task stays" there "$field"
hand key esc; sleep 0.8

# A whole email, about 9,000 characters, as the name of a task.
long="Robot email "; for _ in $(seq 1 150); do long="${long}Dear students, please be reminded that the paper is due soon. "; done
hand key cmd+n; sleep 1.2; paste "$long"; shot paste-email
try 26 "an email pasted by mistake: Listy still answers" quick_enough 4
try 26 "it's added" hand press --role button "Add"
sleep 2
for k in 1 2 3 4 5; do
    hand key "cmd+$k"; sleep 1.5; shot "paste-email-page$k"
    try 26 "⌘$k with it on the list: Listy answers" quick_enough 6
done
try 26 "still running" alive

# The same on the desktop, as a note, in the list and on the rail.
while read -r view args <&3; do
    # shellcheck disable=SC2086
    start --demo-page today --demo-desk $args
    hand key cmd+n; sleep 1.2; paste "$long"; hand press --role button "Add"; sleep 2.5; shot "paste-email-$view" 1400
    try 80 "the desktop's $view with it: Listy answers" quick_enough 6
done 3<<'L'
notes --demo-desk-view notes
list --demo-desk-view notes --demo-notes-style list
rail --demo-desk-view rail
both --demo-desk-view both
L
