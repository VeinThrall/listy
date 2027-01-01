# TRIAL, goes again: a pen on one ticket, a key, and a drag at another ticket, hundreds of times, to see who throws a range that isn't there.
. "$HERE/desk.sh"
whole="$APP"
cp -R "$APP" "$WORK/Listy.app"; codesign --force --entitlements Support/Release.entitlements --sign - "$WORK/Listy.app" 2>/dev/null
clang -fobjc-arc -dynamiclib -framework Foundation "$HERE/thrown.m" -o "$WORK/thrown.dylib" && { APP="$WORK/Listy.app"; LOAD="$WORK/thrown.dylib"; }
start --demo-page today --demo-desk --demo-desk-view both --demo-printer --demo-receipt --demo-rails 2
RANDOM=$((GITHUB_RUN_ID % 32000)); echo "seed $((GITHUB_RUN_ID % 32000))"
places() { hand tree | grep -E "StaticText [0-9]+,[0-9]+ [0-9]+x1[0-9] .*$1" | sed -E 's/^ *StaticText ([0-9]+),([0-9]+) ([0-9]+)x.*/\1 \2 \3/' | awk '$1 > 0 && $2 > 60 && $2 < 1000 { print int($1 + $3 / 2), $2 + 6 }'; }
keys=(down up left right cmd+a shift+down shift+right cmd+down cmd+left cmd+right)
began="$(date +%s)"; n=0
while [ $(($(date +%s) - began)) -lt "${WRITES:-900}" ] && alive; do
    n=$((n + 1))
    heads=(); while read -r l; do heads+=("$l"); done <<< "$(places "#[0-9]{4}")"
    tails=(); while read -r l; do tails+=("$l"); done <<< "$(places "(School calendar|Added by you|, 11:59 PM)")"
    [ "${#heads[@]}" -gt 1 ] && [ "${#tails[@]}" -gt 1 ] || { hand key esc; continue; }
    # shellcheck disable=SC2086
    hand clickat ${heads[$((RANDOM % ${#heads[@]}))]}
    [ $((RANDOM % 3)) -gt 0 ] || { sleep 0.3; hand type "Robot ${n} writes a line"; }
    hand key "${keys[$((RANDOM % ${#keys[@]}))]}"
    t=(${tails[$((RANDOM % ${#tails[@]}))]})
    hand dragat "${t[0]}" "${t[1]}" $((t[0] + RANDOM % 180 - 90)) $((t[1] + RANDOM % 120 - 60)) "0.$((RANDOM % 8 + 1))"
    hand tree > /dev/null
    if [ -s "$WORK/who-threw.txt" ]; then echo "after $n: thrown"; break; fi
done
echo "$n times in $(($(date +%s) - began)) s"
try T1 "it keeps running" alive
echo "::group::who threw it"; cut -c1-170 "$WORK/who-threw.txt" 2>/dev/null | head -240; echo "::endgroup::"
log show --start "$since" --style compact --predicate "processID == $PID AND category == 'HIExceptions'" 2>/dev/null | tail -n +2 | head
try T2 "nothing is thrown" test ! -s "$WORK/who-threw.txt"
shot writes
APP="$whole"; LOAD=""
