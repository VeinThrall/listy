# Macs set to another language or region: other digits, calendars, weeks and clocks, and from right to left.
. "$HERE/real.sh"
fresh; quit
due() { python3 - "$DATA/manual-tasks.json" "$1" <<'P'
import json, sys
print(next(t["due"] for t in json.load(open(sys.argv[1])) if sys.argv[2] in t["title"]))
P
}
want="$(date -v+1d +%Y-%m-%d)T09:00:00Z"; [ "$(TZ=Asia/Manila date +%d)" = "$(date +%d)" ] || want="$(date -v+2d +%Y-%m-%d)T09:00:00Z"
while read -r name lang region <&3; do
    try 101 "$name: it opens" real -AppleLanguages "($lang)" -AppleLocale "$region"
    new_task "Robot $name tomorrow 5pm"
    try 101 "$name: “tomorrow 5pm” is tomorrow at five" is "$(due "Robot $name")" "$want"
    try 101 "$name: and the words are left out" test "$(grep -c "Robot $name\"" "$DATA/manual-tasks.json")" -eq 1
    hand key cmd+1; sleep 1; shot "in-$name-today" 800
    hand key cmd+3; sleep 1; shot "in-$name-calendar" 800
    hand key cmd+5; sleep 1; shot "in-$name-report" 800
    settings_page Reminders; shot "in-$name-settings" 800; hand key cmd+w; sleep 0.5
    hand key cmd+2; sleep 1; hand names "~Robot $name" | head -3
    try 101 "$name: every page opens" alive
    quit
done 3<<'L'
Arabic ar ar_SA
Thai th th_TH
Japanese ja ja_JP@calendar=japanese
German de de_DE
Hebrew he he_IL@calendar=hebrew
Persian fa fa_IR
Turkish tr tr_TR
L
real
try 101 "back in English they're all there" test "$(grep -c '"title" : "Robot' "$DATA/manual-tasks.json")" -eq 7
offline
