# Reminders, as notices of macOS. Nobody can press Allow here, so the answer is put where macOS keeps it.
. "$HERE/real.sh"
BOX="$HOME/Library/Group Containers/group.com.apple.usernoted"
notices() { sudo sqlite3 "$BOX/db2/db" "select datetime(r.delivered_date + 978307200, 'unixepoch'), hex(r.data) from record r join app a using (app_id) where a.identifier like '%$ID%'" 2>&1 | python3 -c '
import plistlib, sys
for l in sys.stdin:
    when, _, data = l.strip().partition("|")
    try: r = plistlib.loads(bytes.fromhex(data)).get("req", {}); print(when, r.get("titl"), "|", r.get("body"), "|", r.get("cate"), r.get("iden"))
    except Exception as e: print(l[:200].strip(), e)'; }
prefs() { sudo find "$HOME/Library/Preferences" "$BOX" -name '*ncprefs*' -o -name '*usernoted*' -name '*.plist' 2>/dev/null; }
# allow_notices: as if Allow was pressed. Prints what was there.
allow_notices() {
    prefs | while read -r f; do
        echo "in $f"
        sudo python3 - "$f" "$ID" <<'P'
import plistlib, sys
f, me = sys.argv[1:]
d = plistlib.load(open(f, "rb"))
apps = d.get("apps")
print("keys", list(d)[:12], "apps", len(apps or []))
if apps is None: sys.exit()
# (A shared or mirrored screen, which GitHub's may count as, keeps notices away.)
quiet = d.get("dnd_prefs")
if isinstance(quiet, bytes):
    q = plistlib.loads(quiet); print("quiet when:", q)
    for k in list(q) + ["dndMirrored", "dndDisplaySleep", "dndDisplayLock"]:
        if k.startswith("dnd") and isinstance(q.get(k, False), bool): q[k] = False
    d["dnd_prefs"] = plistlib.dumps(q, fmt=plistlib.FMT_BINARY)
for a in apps:
    if a.get("auth") and not me in a.get("bundle-id", ""): print("one that may:", {k: v for k, v in a.items() if k not in ("req", "src")}); break
mine = [a for a in apps if a.get("bundle-id") == me]
print("Listy:", [{k: v for k, v in a.items() if k not in ("req", "src")} for a in mine])
if not mine: mine = [{"bundle-id": me, "path": "/Applications/Listy.app"}]; apps += mine
for a in mine: a["auth"] = 7; a["flags"] = (a.get("flags", 0) | 0x2000000 | 0b1000000001110) & ~0x40
plistlib.dump(d, open(f, "wb"), fmt=plistlib.FMT_BINARY)
P
    done
    killall cfprefsd usernoted NotificationCenter 2>/dev/null; sleep 4
}
fresh
settings_page Reminders; shot notices-before
hand names "Notifications are off for Listy"
sudo log show --last 3m --style compact --predicate "(process == 'usernoted' or process == 'usernotificationsd' or process == 'Listy') and (eventMessage contains[c] 'authoriz' or eventMessage contains '$ID')" 2>/dev/null | tail -25 | cut -c1-260
quit; allow_notices; real
settings_page Reminders; shot notices-after
try 117 "allowed, it says nothing about it" gone "Notifications are off for Listy" 3
hand press --role popupbutton --by "Remind me" "Off"; sleep 0.7; hand press --role menuitem "1 hour before"
try 118 "an hour before" saved reminderLead hour

# The daily report in five minutes, the exams' notice in six. (Listy's time zone is Manila's here, and this Mac's is another one.)
quit
now=$(( 10#$(TZ=Asia/Manila date +%H) * 60 + 10#$(TZ=Asia/Manila date +%M) ))
python3 - "$ID" $((now + 5)) $((now + 6)) <<'P'
import json, plistlib, subprocess, sys
me, daily, exam = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
d = plistlib.loads(subprocess.check_output(["defaults", "export", me, "-"]))
c = json.loads(d["config"]); c["dailyReportMinute"] = daily; c["examHeadsUpMinute"] = exam
d["config"] = json.dumps(c).encode()
subprocess.run(["defaults", "import", me, "-"], input=plistlib.dumps(d), check=True)
P
real; hand key cmd+1; sleep 0.6
clock() { TZ=Asia/Manila date -v+"$1"M '+%-I:%M%p' | tr 'APM' 'apm'; }
new_task "Robot reminder today $(clock 63)"
new_task "Robot finished today $(clock 63)"
new_task "Robot later today $(clock 64)"
new_task "Robot timer today $(clock 65)"
new_task "Midterm robots $(TZ=Asia/Manila date -v+3d '+%b %-d') 3pm"
shot notices-tasks
hand press --by "~Robot finished" --role button "Done"; sleep 2
echo "waiting:"; notices
came() { notices | grep "^20" | grep -q "$1"; }
# arrives TITLE: waits for it, and leaves what the notice looks like.
arrives() {
    for _ in $(seq 1 40); do came "$1" && break; sleep 5; done
    try 118 "“$1” comes" came "$1"
    sleep 1; shot "notice-${1// /-}"; hand --app "$CENTER" tree all | head -40
}
# open_center: the list of notices, from the clock in the menu bar, as people do when they've missed one.
open_center() { osascript -e 'tell application "Finder" to activate'; sleep 0.5; hand clickat 1840 14; sleep 2; }
# answer_on TASK BUTTON: on its banner if there is one, else in the list.
answer_on() {
    hand --app "$CENTER" act "~$1" "$2" 2>/dev/null && { echo "on the banner"; return 0; }
    open_center; shot "center-${1// /-}"; echo "::group::the list of notices"; hand --app "$CENTER" tree all; echo "::endgroup::"
    hand --app "$CENTER" act "~$1" "$2"
}
# answers TASK BUTTON: (not inside try, which keeps the pictures to itself.)
answers() { local code; answer_on "$1" "$2"; code=$?; try 119 "“$2” can be pressed on it" test $code = 0; }
CENTER=com.apple.notificationcenterui
arrives "Robot reminder"
got="$(notices)"
try 118 "once" test "$(echo "$got" | grep -c "Robot reminder")" = 1
try 118 "and says when it's due" has "$(echo "$got" | grep "Robot reminder")" "Due in"
answers "Robot reminder" "Done"
sleep 3; try 119 "the task is done" gone "~Robot reminder" 6
arrives "Robot later"
answers "Robot later" "In an hour"
sleep 3; try 119 "it waits for an hour from now" has "$(notices | grep -v "^20")" "again-"
arrives "Robot timer"
answers "Robot timer" "Start timer"
sleep 3; shot notices-timer
try 119 "the timer runs" there "~keep the minutes so far"
arrives "Daily report"
arrives "Time to start reviewing"
got="$(notices)"; echo "$got"
try 121 "the finished one's doesn't come" hasnt "$got" "Robot finished"
offline
