# What the other parts leave out: a task that's late, a repeating one on other days, a station you pick yourself, the report's weeks, the tab
# at the screen's edge, calendars that can't be read, and Listy without its icon in the Dock or its ticket in the menu bar.
field="What do you need to do?"
slashed() { manila -v"$(printf '%+d' "$1")d" +%m/%d/%Y; }
add() { hand key cmd+n; there "$field" && hand typing 4 && hand type "$1" && sleep 0.8 && hand press --role button "Add" && sleep 1.2; }
details() { menu "$1" "Details" && there "Close"; }

start --demo-page orders --demo-tasks-view rail
try 112 "a task from yesterday" add "Robot lab report $(slashed -1) 5pm"
try 54 "its ticket says it's missed" there "~Robot lab report, missed $(when -1 17)"
now="$(manila -v+2M +%H:%M)"
try 112 "one that's due in two minutes" add "Robot soon today $now"
try 54 "one is missed" there "1 missed: see them"
try 54 "when its time has passed, two are, without touching anything" there "2 missed: see them" 170
shot rest-missed
try 54 "the missed list opens" hand press --role button "2 missed: see them"; sleep 1; shot rest-missed-list
try 54 "both are on it" there "Robot soon"
try 54 "one is ticked there" hand press --by "Robot lab report" --role button "Done"; sleep 0.6
hand press --role button "Close"; sleep 1.5
try 54 "and only the other one is missed" there "1 missed: see them"
hand status; sleep 1
try 112 "the menu bar says one is late" there "1 late: see them"
try 112 "LATE" hand press "1 late: see them"; sleep 0.8; shot rest-late
try 112 "it's the right one" there "~Robot soon"
try 112 "on the list of late ones" there "LATE"
try 112 "back to what's next" hand press "Back to what's next"
hand status; sleep 0.8

# A repeating task on another day.
try 32 "one that repeats" add "Robot reading $(slashed 3) 8am every week"
try 32 "it's on the rail" there "~Robot reading, due $(when 3)"
try 32 "its details" details "Robot reading"
try 32 "Edit" hand press --role button "Edit"; sleep 1.4
read -r x y w h <<< "$(hand find "Due" --role datetimearea)"; echo "the date is at $x $y, $w by $h"
# (A click on the month, one to the right, two up: two days later.)
try 32 "two days later" hand clickat $((x + 10)) $((y + h / 2)); hand key right up up; sleep 0.4; shot rest-moved
try 32 "Save" hand press --role button "Save"; sleep 1.4
try 32 "its ticket is two days later" there "~Robot reading, due $(when 5)"
try 32 "and not on the old day too" gone "~Robot reading, due $(when 3)" 2
try 32 "it's ticked" hand press --by "~Robot reading, due $(when 5)" --role button "Done"
try 32 "the next one is a week after that" there "~Robot reading, due $(when 12)" 8

# A station you pick yourself.
hand key cmd+n; there "$field"; hand typing 4; hand type "Robot thing $(slashed 2) 9am"; sleep 0.6
try 39 "Discussion, in the New task window" hand press --role button "Discussion"; sleep 0.4; shot rest-station
try 39 "Add" hand press --role button "Add"; sleep 1.2
try 39 "only Discussion" hand press --role button "~Discussion, "; sleep 1
try 39 "it hangs there" there "~Robot thing"
try 39 "it can be moved to another one" details "Robot thing"
hand press --role button "Edit"; sleep 1.4
try 39 "to Exam" hand press --role button "Exam"; sleep 0.3
hand press --role button "Save"; sleep 1.4
try 39 "it's gone from Discussion" gone "~Robot thing" 3
hand press --role button "~All, " 2>/dev/null; sleep 0.8; hand press --role button "~Exam, "; sleep 1; shot rest-exam
try 39 "and hangs in Exam" there "~Robot thing"

# The report's weeks.
start --demo-page report
for week in "School week" "Week ahead" "Whole week"; do
    hand click --role button "$week" 2>/dev/null; sleep 1; shot "rest-report-${week// /-}"
    try 70 "$week: the paper says so" has "$(hand names "$week" | grep -v Button)" "$week"
done

# The tab at the screen's edge.
start --demo-page today --demo-desk --demo-desk-view rail
hand hoverat 700 500; sleep 0.6
. "$HERE/desk.sh"
try 107 "the tab is there" up "Listy tab"
read -r x y w h <<< "$(win "Listy tab")"; wide="$(hand windows | awk '$2 >= 0 && $4 > m { m = $4 } END { print m }')"
echo "the tab's window is at $x $y, $w by $h; the widest window is $wide"
edge=$((x + 250 - 20 - 6)); mid=$((y + h / 2))
hand hoverat "$edge" "$mid"
try 107 "pointing at it brings it out" event "peek tab out"
sleep 0.6; shot rest-tab
next="$(hand tree | grep -A12 'Listy tab' | grep -m1 'Button' )"; echo "on it: $next"
try 107 "it has the next task's box" hand click --in "Listy tab" "Done"
try 107 "a click on the box finishes it, with Undo" there "Undo"
hand press "Undo"; sleep 1.5; : > "$EVENTS"
hand hoverat 700 500; sleep 1; hand hoverat "$edge" "$mid"; sleep 1
hand clickat "$edge" "$mid"
try 107 "a click on the tab brings everything in front" event "peek up"
hand key esc; sleep 1.5; : > "$EVENTS"
try 107 "it's dragged to the other side" hand dragat "$edge" "$mid" 40 $((mid + 150)) 1.2
try 107 "and lets go there" event "dropped peek tab"; sleep 1
read -r x2 y2 _ _ <<< "$(win "Listy tab")"; echo "now it's at $x2 $y2"
try 107 "at the left edge, further down" test "$x2" -lt 0 -a "$y2" -gt $((y + 100))
hand hoverat 700 500; sleep 1; : > "$EVENTS"; hand hoverat 6 $((y2 + h / 2))
try 107 "there it comes out too" event "peek tab out"
shot rest-tab-left
hand rightat 6 $((y2 + h / 2)); sleep 0.8
try 107 "Hide this tab" hand choose "Hide this tab"
try 107 "it's gone" away "Listy tab"
settings_page() { hand key "cmd+,"; sleep 1.2; hand press --role button "$1"; sleep 1; }
hand menu Go Today; sleep 1; settings_page General
try 107 "and back from Settings" hand press --role checkbox --by "Tab at the edge of the screen" "0|1"
try 107 "it's there again" up "Listy tab"

# Without its icon in the Dock, and without its ticket in the menu bar.
kind() { lsappinfo info -only ApplicationType "$PID" 2>/dev/null | sed -E 's/.*="?([A-Za-z]+)"?.*/\1/'; }
try 116 "it has an icon in the Dock" is "$(kind)" Foreground
try 116 "Never in the Dock" hand press --role checkbox --by "Never in the Dock" "0|1"; sleep 1.5
try 116 "the icon goes" is "$(kind)" UIElement
shot rest-nodock
hand key cmd+w; sleep 0.8; hand key cmd+w; sleep 1
try 116 "without a window it keeps running" alive
hand status; sleep 1.2
try 116 "the menu bar opens it" hand press "Open Listy"; sleep 2
try 116 "its window is back" up "Today|Listy"
settings_page General
try 116 "the icon is allowed again" hand press --role checkbox --by "Never in the Dock" "0|1"; sleep 1.5
try 116 "and there" is "$(kind)" Foreground
try 116 "not in the menu bar any more" hand press --role checkbox --by "Keep running in the menu bar" "0|1"; sleep 1.5
try 116 "its ticket is gone from the menu bar" hasnt "$(hand tree)" "MenuExtra"
shot rest-nobar
was="$PID"; hand key cmd+w; sleep 1; hand key cmd+w; sleep 3
try 116 "closing the last window quits it" bash -c "! kill -0 $was 2>/dev/null"
PID=""

# Today, when your calendars can't be read, or there's nothing yet.
for first in "trouble:Couldn't read your calendars" "setup:Nothing here yet" "reading:Reading your tasks" "allow:Allow" "clear:Kitchen's clean"; do
    start --demo-page today --demo-today "${first%%:*}"; shot "rest-today-${first%%:*}"
    try 25 "${first%%:*}: Today says so" there "~${first#*:}"
    case "$first" in
        setup*) try 25 "Connect opens Connections" hand press --role button "Connect"; try 25 "and it does" up "Connections" ;;
        trouble*) try 25 "it has a button to try again" there "Try again" ;;
    esac
done
