# A Mac without room, and a disk that can't be written to. Listy's folder is a small disk of its own here.
. "$HERE/real.sh"
fresh
new_task "Robot before tomorrow 5pm"; kept_task "Robot before"
quit
DISK="$WORK/small.dmg"
hdiutil create -quiet -size 12m -fs HFS+ -volname small "$DISK"
attach() { hdiutil attach -quiet -nobrowse -owners on "$@" -mountpoint "$DATA" "$DISK"; }
detach() { quit; for _ in 1 2 3 4 5; do hdiutil detach -quiet "$DATA" && return; sleep 1; done; hdiutil detach -quiet -force "$DATA"; }
fill() { dd if=/dev/zero of="$DATA/filler" bs=64k 2>/dev/null; dd if=/dev/zero of="$DATA/filler2" bs=512 2>/dev/null; df -k "$DATA" | tail -1; }
room() { rm -f "$DATA/filler" "$DATA/filler2"; }
mv "$DATA" "$WORK/mine"; mkdir -p "$DATA"; attach; cp "$WORK/mine/"*.json "$DATA/"; ls -la "$DATA"
try 142 "Listy opens with its data on a small disk" real
try 142 "the task is there" there "~Robot before"
fill
new_task "Robot without room tomorrow 6pm"
hand key cmd+1; sleep 1; shot no-room
try 142 "without room it says so" there "~couldn't save"
try 142 "the new task is on the list all the same" there "~Robot without room"
try 142 "what was there is whole" python3 -m json.tool "$DATA/manual-tasks.json"
room
open -a Finder; sleep 1.5; open "$REAL"; sleep 2
try 142 "once there's room it's saved by itself" kept_task "Robot without room"
try 142 "and it doesn't say so any more" gone "~couldn't save"
fill
new_task "Robot second without room tomorrow 7pm"
room; hand key cmd+q; sleep 3
try 142 "quitting saves it too" kept_task "Robot second without room"
PID=""; fill
try 142 "it opens on a full disk" real
try 142 "with everything on it" there "~Robot second without room"
room; detach; attach -readonly
try 142 "it opens when the disk can't be written to" real
try 142 "with everything on it" there "~Robot second without room"
new_task "Robot readonly tomorrow 8pm"; hand key cmd+1; sleep 1; shot readonly
try 142 "and says it can't save" there "~couldn't save"
try 142 "and keeps running" alive
detach
rmdir "$DATA" 2>/dev/null
# An empty file, as a Mac that lost its power can leave one.
rm -rf "$DATA"; mv "$WORK/mine" "$DATA"; for f in "$DATA"/*.json; do : > "$f"; done
try 142 "it opens with empty files" real
new_task "Robot after nothing tomorrow 5pm"
try 142 "and saves again" kept_task "Robot after nothing"
offline
