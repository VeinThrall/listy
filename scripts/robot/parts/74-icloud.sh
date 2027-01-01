# Tasks kept in iCloud Drive. GitHub's Macs have none, so a folder is made where macOS keeps it. Another Mac is played by
# changing the files in it while Listy is open.
. "$HERE/real.sh"
DRIVE="$HOME/Library/Mobile Documents/com~apple~CloudDocs"
[ -e "$DRIVE" ] && echo "there's a drive already" || mkdir -p "$DRIVE"
ls -la "$HOME/Library/Mobile Documents"
CLOUD="$DRIVE/Listy"
away() { open -a Finder; sleep 1.5; open "$REAL"; sleep 2.5; }
in_cloud() { for _ in $(seq 1 12); do grep -rqs "$1" "$CLOUD" && return 0; sleep 0.25; done; echo "“$1” isn't in iCloud Drive" >&2; return 1; }
keep_in() { settings_page Privacy; hand press --role popupbutton --by "Keep my tasks and notes in" "$1"; sleep 0.8; hand press --role menuitem "$2"; sleep 1.5; }
fresh
new_task "Robot homework tomorrow 5pm"; kept_task "Robot homework"
try 128 "iCloud Drive is picked" keep_in "This Mac only" "iCloud Drive"
shot icloud-settings
try 128 "and kept" saved dataLocation iCloud
try 128 "the task has gone along" in_cloud "Robot homework"
try 128 "and isn't on this Mac any more" test ! -e "$DATA/manual-tasks.json"
hand key cmd+w; sleep 0.5; hand key cmd+1; sleep 1
try 128 "it's still on the list" there "~Robot homework"
new_task "Robot essay tomorrow 6pm"
try 128 "a new one goes there too" in_cloud "Robot essay"

# other WHAT: another Mac adds a task, or ticks one.
other() { python3 - "$CLOUD" "$@" <<'P'
import datetime as d, json, os, sys
folder, what, title = sys.argv[1:4]
iso = lambda t: t.strftime("%Y-%m-%dT%H:%M:%SZ")
now = d.datetime.now(d.timezone.utc)
f = os.path.join(folder, "manual-tasks.json"); tasks = json.load(open(f))
if what == "add":
    tasks.append({"id": "manual:other-" + title.replace(" ", "-"), "title": title, "kind": "Assignment", "due": iso(now + d.timedelta(days=1)), "allDay": False}); json.dump(tasks, open(f, "w"))
if what == "tick":
    t = next(t for t in tasks if t["title"] == title)
    g = os.path.join(folder, "completed.json"); done = json.load(open(g)) if os.path.exists(g) else []
    done.append({"id": t["id"], "title": title, "due": t["due"], "completedAt": iso(now)}); json.dump(done, open(g, "w"))
P
}
sleep 1.5; other add "Robot from the other Mac"; away
try 128 "one from another Mac turns up" there "~Robot from the other Mac"
sleep 1.5; other add "Robot second from there"
new_task "Robot at the same time tomorrow 7pm"
try 128 "one added here right after it" in_cloud "Robot at the same time"
try 128 "doesn't take it away" in_cloud "Robot second from there"
sleep 1.5; other tick "Robot essay"; away; hand key cmd+2; sleep 1
try 128 "ticked there, it's done here" gone "~Robot essay, due" 4
shot icloud-tasks

# iCloud Drive goes off while Listy is open, and comes back.
mv "$DRIVE" "$DRIVE-off"; away; hand key cmd+1; sleep 1; shot icloud-off
try 128 "iCloud Drive off, it keeps running" alive
new_task "Robot while it is off tomorrow 8pm"; sleep 1
quit; real; hand key cmd+1; sleep 1; shot icloud-off-again
try 128 "opened without it, it says so" there "~turned off"
quit; rm -rf "$DRIVE"; mv "$DRIVE-off" "$DRIVE"; real
try 128 "back on, everything's there" there "~Robot homework"
try 128 "and nothing says it's off" gone "~turned off" 3
try 128 "what you added meanwhile too" there "~Robot while it is off"
try 128 "and it's in iCloud Drive now" in_cloud "Robot while it is off"
echo "where it is:"; grep -rl "Robot while it is off" "$DATA" "$CLOUD"; ls -la "$DATA" "$CLOUD"
keep_in "iCloud Drive" "This Mac only"; shot icloud-back
try 128 "back to this Mac" saved dataLocation thisMac
try 128 "with the tasks" kept_task "Robot homework"
try 128 "and a copy stays in iCloud Drive" in_cloud "Robot homework"
ls -la "$DATA" "$CLOUD"
quit; rm -rf "$DRIVE"
offline
