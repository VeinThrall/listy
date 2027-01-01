# Every setting in the real app: it's kept, and it's still there when Listy opens again.
. "$HERE/real.sh"
fresh
new_task "Robot homework tomorrow 5pm"
flip() { # LINE NAME KEY: there and back
    local was; was="$(setting "$3")"
    local other=true; [ "$was" = true ] && other=false
    try "$1" "$2" switch "$2"
    try "$1" "$2 is kept" saved "$3" $other
}
settings_page General
items() { sudo -n true 2>/dev/null && sudo perl -e 'alarm 15; exec @ARGV' sfltool dumpbtm 2>/dev/null | grep -B4 -A8 "local.listy.app" | grep -iE "name|disposition|identifier|url" | head; }
echo "before:"; items; shot login-before
hand value --role checkbox --by "Open at login" "0|1"
try 139 "Open at login" switch "Open at login"
sleep 2; echo "after a click:"; items; shot login-after; hand value --role checkbox --by "Open at login" "0|1"
switch "Open at login"; sleep 2; echo "after another:"; items; hand value --role checkbox --by "Open at login" "0|1"
flip 129 "Tab at the edge of the screen" peekTab
flip 129 "Never in the Dock" hideDockIcon
flip 129 "Never in the Dock" hideDockIcon
flip 129 "Keep running in the menu bar" keepInMenuBar
flip 129 "Keep running in the menu bar" keepInMenuBar
# By a click, and the way VoiceOver does it.
for how in click press; do
    was="$(setting soundEffects)"; other=true; [ "$was" = true ] && other=false
    try 127 "Sounds, by a $how" hand $how --role checkbox "Sounds"
    try 127 "is kept" saved soundEffects $other
    hand names --role checkbox "Sounds"; shot "sounds-$how"
    [ "$(setting soundEffects)" = true ] || { hand click --role checkbox "Sounds"; sleep 0.6; }
done
# (By part of the world, tried on 1 January 2027, it wasn't faster: 2.0 and 2.6 s the first time on GitHub's Macs, against 1.0
# to 1.4 s for the one long menu. After that both take 0.1 to 0.3 s.)
for _ in 1 2 3; do echo "the menu with the time zones: $(hand opens --role popupbutton "Asia/Manila" 2>&1) ms"; sleep 1; hand key esc; sleep 0.8; done
hand press --role popupbutton "Asia/Manila"; sleep 0.8
try 128 "another time zone" hand press --role menuitem "~Honolulu"
sleep 1; shot time-zone
try 128 "is kept" saved timeZoneID "Pacific/Honolulu"
grep -rh "Robot homework" "$DATA" | head -c 600; echo
for n in "Look ahead 30 days:daysAhead:37" "Look back 14 days:daysBack:21" "Refresh every 15 minutes:refreshMinutes:20"; do
    IFS=: read -r label key next <<< "$n"
    at="$(hand find --role incrementor --by "$label" "30|14|15")"; read -r x y w h <<< "$at"
    hand clickat $((x + w / 2)) $((y + h / 4)); sleep 0.6
    try 129 "$label, one more" saved "$key" "$next"
done
settings_page Look
for a in Dark Black Light; do
    hand press --role button "$a"; sleep 1; shot "look-$a" 800
    try 131 "$a is kept" saved appearance "$(echo "$a" | tr '[:upper:]' '[:lower:]')"
done
hand press --role button "UP colors"
try 131 "UP colors are kept" saved school up
hand press --role button "Both"
try 131 "how tasks look is kept" saved tasksView both
for look in "Corner café:cafe" "Green kitchen:tiles" "Pastry case:pastry" "Kitchen:kitchen" "Evening café:evening"; do
    try 131 "${look%:*}" hand press --role button "${look%:*}"
    try 131 "${look%:*} is kept" saved railLook "${look#*:}"
    sleep 1; shot "look-${look#*:}" 800
done
for _ in 1 2; do
    was="$(setting taskNotesOnDesktop)"; other=true; [ "$was" = true ] && other=false
    try 131 "On the desktop, the way VoiceOver does it" switch "On the desktop"
    try 131 "is kept" saved taskNotesOnDesktop $other
done
settings_page Stations
hand press "Add a station"; sleep 0.8; shot station-new
setting stations | head -c 1500; echo
hand press --role button --nth 1 "Delete"; sleep 0.8
hand tree | grep -c "Move up"
try 133 "Restore the default stations" hand press "Restore the default stations"
sleep 0.8; frozen 5; shot stations-ask; hand press --role button "Restore defaults"; sleep 0.6; shot stations-restored
try 133 "Exam is back" there "exam, midterm, finals"
# Quick clicks at the same place. (The rows move under the pointer: they went to the next station.)
order() { setting stations | python3 -c 'import json, sys; print(" ".join(s["name"] for s in json.load(sys.stdin)))'; }
hand double "Move up" --role button --by "Deadline" --times 3 --pause 0.3; sleep 0.8; shot stations-up
try 133 "three clicks on Deadline's upper arrow take it three up" is "$(order)" "Exam Deadline Quiz Assignment Discussion Other"
hand double "Move down" --role button --by "Exam" --pause 0.3; sleep 0.8
try 133 "two on Exam's lower one take it two down" is "$(order)" "Deadline Quiz Exam Assignment Discussion Other"
hand double "Delete" --role button --by "Quiz" --pause 0.3; sleep 0.8; shot stations-bin
try 133 "a double click on a bin is for one station" is "$(order)" "Deadline Exam Assignment Discussion Other"
try 133 "Undo" hand press "Undo"; sleep 0.8
try 133 "brings it back where it was" is "$(order)" "Deadline Quiz Exam Assignment Discussion Other"
hand press "Restore the default stations"; sleep 0.8; hand press --role button "Restore defaults"; sleep 0.6
settings_page Privacy
hand press "Show my data in Finder"; sleep 2; windows_of_macos | grep Finder | head -4
osascript -e 'tell application "Finder" to get name of window 1' | tee "$WORK/finder.txt"
try 135 "Finder opens where Listy's folder is" has "$(cat "$WORK/finder.txt")" "Application Support"
osascript -e 'tell application "Finder" to close every window' >/dev/null 2>&1

before="$(for k in hideDockIcon soundEffects timeZoneID daysAhead daysBack refreshMinutes appearance school tasksView peekTab railLook reminderLead stations; do setting $k; done | tr '\n' ' ')"
quit; real
after="$(for k in hideDockIcon soundEffects timeZoneID daysAhead daysBack refreshMinutes appearance school tasksView peekTab railLook reminderLead stations; do setting $k; done | tr '\n' ' ')"
try 129 "all of them are there after opening again ($after)" is "$after" "$before"
settings_page General
try 129 "and shown" there "Look ahead 37 days"
settings_page Look; shot look-after
try 131 "Evening café is still picked" has "$(hand names --role button "Evening café")" " ON "
hand press --role button "Kitchen"; sleep 1
try 131 "back to Kitchen" saved railLook kitchen
try 131 "with the school's colors back" there "UP colors"

settings_page Reminders; shot reminders
for how in click press; do
    was="$(setting dailyReport)"; other=true; [ "$was" = true ] && other=false
    try 120 "Daily report, by a $how" hand $how --role checkbox "Daily report"
    try 120 "is kept" saved dailyReport $other
done
try 117 "Remind me" hand press --role popupbutton "Off"
sleep 0.8; hand tree | grep MenuItem | head -12
hand press --role menuitem --nth 2 "~before"; sleep 1.5; setting reminderLead; shot reminders-on
hand tree | grep -i "notifications are off"

try 115 "About Listy" hand menu Listy "About Listy"
try 115 "is there" there "~CC BY" 20
shot about; hand key cmd+w; sleep 0.8

mkdir -p "$HOME/Documents/Listy Prep"
settings_page Privacy
try 136 "Delete all my data" hand press "~Delete all my data"
sleep 1; shot delete-ask; frozen 5; shot delete-ask-later
try 136 "it asks first" there "~can't be undone"
hand press --role button "Cancel"; sleep 0.8
try 136 "Cancel keeps it" kept_task "Robot homework"
hand press "~Delete all my data"; sleep 1
try 136 "Delete everything" hand press --role button "Delete everything"
sleep 2.5; shot deleted
echo "left:"; find "$DATA" "$HOME/Documents" -type f | head; defaults read "$ID" | cut -c1-160 | head -40
try 136 "the task is gone from the files" bash -c "! grep -rqs 'Robot homework' '$DATA'"
try 136 "and from the screen" gone "~Robot homework" 3
quit; real
try 136 "and it stays gone" gone "~Robot homework" 2
offline
