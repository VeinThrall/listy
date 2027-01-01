# Updating from an older Listy (build 70, 22 December 2026), with a term's worth of tasks, ticks, notes and settings on the Mac.
. "$HERE/real.sh"
fresh; quit
rm -rf "$DATA"; mkdir -p "$DATA"
defaults write "$ID" config -data "$(python3 "$HERE/older.py" "$DATA")"
done_before="$(grep -c completedAt "$DATA/completed.json")"
# While it opens it never says there's nothing to do.
open --env DYLD_INSERT_LIBRARIES="$WORK/noicons.dylib" "$REAL" --args -ApplePersistenceIgnoreState YES
idle=""; looks=0
for _ in $(seq 1 30); do t="$(hand tree 2>/dev/null)"; [[ "$t" == *Good* ]] && looks=$((looks + 1)); [[ "$t" == *"Kitchen's clean"* ]] && idle=yes; sleep 0.1; done
PID="$(pgrep -n -x Listy)"
try 141 "opening, it never says the kitchen's clean (looked $looks times)" test -z "$idle" -a "$looks" -gt 0
try 141 "Listy opens with what an older one left" real
shot older-today
try 141 "the setup doesn't come back" gone "Skip the setup" 2
try 142 "nothing is said to be wrong" gone "~couldn't read" 2
for page in "1:today" "2:tasks" "3:calendar" "4:four" "5:five" "6:six"; do hand key "cmd+${page%%:*}"; sleep 1.5; shot "older-${page#*:}" 800; done
try 141 "every page opens" alive
hand key cmd+2; sleep 1
try 141 "the pinned task is there" there "~Robot pinned essay"
try 141 "the one without a day too" there "~Robot someday"
try 141 "the one that repeats too" there "~Robot weekly quiz"
try 141 "what was on an old note is a task now" there "~Robot locker code"
try 141 "the old note's file has gone" test ! -e "$DATA/notes.json"
try 141 "nothing was set aside" test -z "$(find "$DATA" -name '*.kept*')"
try 141 "school work from before shows nowhere" gone "~Canvas later" 1
new_task "Robot after the update tomorrow 5pm"
try 141 "a new task is kept" kept_task "Robot after the update"
try 141 "beside the old ones" test "$(grep -c '"id" : "manual:' "$DATA/manual-tasks.json")" -ge 35
try 141 "every tick is still there" test "$(grep -c completedAt "$DATA/completed.json")" -ge "$done_before"
try 141 "and the steps" kept_task "Robot outline"
settings_page General
for s in "daysBack:21" "refreshMinutes:30" "reminderLead:both" "soundEffects:false" "soundVolume:0.4" "examHeadsUpDays:5" "cookMinutes:25" \
         "appearance:dark" "overviewRange:term" "deskView:both" "deskNoteCount:4" "dailyReport:false" "onboardingDone:true"; do
    try 141 "${s%%:*} stays ${s#*:}" saved "${s%%:*}" "${s#*:}"
done
try 141 "your own station is still there" has "$(setting stations)" "Robot lab"
# Settings that make no sense at all: Listy starts with its own.
quit; defaults write "$ID" config -string "nonsense"
try 142 "settings that can't be read don't stop it" real
shot older-nonsense; hand press "Skip the setup" 2>/dev/null; sleep 1; hand key cmd+2; sleep 1
try 142 "and your tasks are there" there "~Robot pinned essay"
offline
