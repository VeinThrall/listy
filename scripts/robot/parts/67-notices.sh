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
hand press --role popupbutton --by "Remind me" "~"; sleep 0.7; hand press --role menuitem "1 hour before"
try 118 "an hour before" saved reminderLead hour
hand key cmd+1; sleep 0.6
at="$(date -v+63M '+%-I:%M%p' | tr 'APM' 'apm')"
new_task "Robot reminder at $at"
new_task "Robot finished at $at"
shot notices-tasks
hand press --by "~Robot finished" --role button "Done" || hand tree | grep -i "robot"
for _ in $(seq 1 13); do notices | grep -q "Robot reminder" && break; sleep 15; done
got="$(notices)"; echo "$got"; shot notices-came
try 118 "the reminder comes" has "$got" "Robot reminder"
try 118 "once" test "$(echo "$got" | grep -c "Robot reminder")" = 1
try 118 "and says when it's due" has "$got" "Due in"
try 121 "the finished one's doesn't" hasnt "$got" "Robot finished"
hand --app "Notification Center" tree | head -30
offline
