# Someone who has no idea what Listy is clicks, types, drags and scrolls at random, for minutes, in every room. Listy has to go
# on running, answer within 2 seconds, keep its paper on the screen and its memory in bounds, and macOS mustn't have
# anything to say about how it draws. Each run walks another way, and says with which seed.
#   "wander seed=123 way=desktop walk=600": that walk again, only on the desktop, for 600 seconds.
#   "wander debug=1": also, in the debugger, who it was that laid out a window in the middle of laying it out, or changed
#   something while it was being drawn. Names of Listy's functions need an app built for the walk (without "from").
#   "wander watch=1": also what it was busy with in each slow moment from its very start. (Looked at all the time, so it's slower.)
#   Not part of "all": with every way below it takes about 40 minutes.
case " $PARTS " in *" wander "*) ;; *) return 0 ;; esac
# given NAME OTHERWISE: what was asked for.
given() { local v; v="$(sed -nE "s/.* $1=([^ ]+) .*/\1/p" <<< " $PARTS ")"; echo "${v:-$2}"; }
SEED="$(given seed "${GITHUB_RUN_ID:-1}")"; WALK="$(given walk 240)"; WAY="$(given way "")"
memory() { ps -o rss= -p "$1" 2>/dev/null | awk '{ print int($1 / 1024) }'; }
# What macOS and SwiftUI complained about while that copy of Listy ran, each once, with how often.
complained() {
    log show --last "$2" --style compact --predicate "processID == $1 AND (messageType == fault OR subsystem == 'com.apple.runtime-issues' OR eventMessage CONTAINS[c] 'AttributeGraph' OR eventMessage CONTAINS[c] 'occurs multiple times' OR eventMessage CONTAINS[c] 'view update' OR eventMessage CONTAINS[c] 'layoutSubtree' OR eventMessage CONTAINS[c] 'unsatisfiable')" 2>/dev/null \
        | tail -n +2 | sed -E 's/^[0-9-]+ [0-9:.]+ +//; s/Listy\[[0-9:a-f]+\]//; s/0x[0-9a-f]+/0x…/g; s/[0-9]{3,}/#/g' | cut -c1-260 | sort | uniq -c | sort -rn | head -25
}
# A copy of Listy that writes down whoever throws something, and how it got there. (Without the hardened runtime, which would keep that out.)
# Its questions have no icon: the walk doesn't press what asks one, but a click on paper behind Settings can land on it, and then Listy waits
# minutes for these Macs' icon service (see noicons.m).
whole="$APP"
cp -R "$APP" "$WORK/Listy.app" && codesign --force --entitlements Support/Release.entitlements --sign - "$WORK/Listy.app" \
    && clang -fobjc-arc -dynamiclib -framework Foundation "$HERE/thrown.m" -o "$WORK/thrown.dylib" && clang -fobjc-arc -dynamiclib -framework AppKit "$HERE/noicons.m" -o "$WORK/noicons.dylib" \
    && { APP="$WORK/Listy.app"; LOAD="$WORK/thrown.dylib:$WORK/noicons.dylib"; }
try W0 "whoever throws something will be written down" test -n "${LOAD:-}"
n=0
while read -r name args <&3; do
    n=$((n + 1))
    [ -z "$WAY" ] || [ "$WAY" = "$name" ] || continue
    walk=$((SEED + n * 1009))
    rm -f "$WORK/who-threw.txt"
    # shellcheck disable=SC2086
    try W0 "$name: it opens" start $args
    before="$(memory "$PID")"; began=$(date +%s); mine="$PID"
    if [ -n "$(given debug "")" ]; then
        debugger "$PID"
        sleep 12
    fi
    eyes=""
    if [ -n "$(given watch "")" ]; then
        # (Two that take turns: while one writes down what it saw, the other looks.)
        for eye in 0 3; do
            (sleep $eye; while kill -0 "$mine" 2>/dev/null; do sample "$mine" 5 10 -mayDie -file "$WORK/look-$(date +%s)-$eye.txt" > /dev/null 2>&1 || sleep 1; done) &
            eyes="$eyes $!"
        done
    fi
    hand wander "$WALK" "$walk" "$OUT/wander-$n.log" > "$WORK/wander.txt" 2>&1; code=$?
    undebug
    # shellcheck disable=SC2086
    [ -z "$eyes" ] || { sleep 8; kill $eyes 2>/dev/null; }
    after="$(memory "$mine")"; took=$((($(date +%s) - began) / 60 + 1))
    echo "-- $name, seed $walk: $(tail -1 "$WORK/wander.txt"). Memory ${before} → ${after:-gone} MB"
    [ $code -eq 0 ] || cat "$WORK/wander.txt"
    why="$(grep -E "^(Listy stopped|SLOW|LOST)" "$WORK/wander.txt" | head -2 | tr '\n' ' ')"
    if [ $code -eq 3 ]; then bad W1 "$name: Listy keeps running"; else why=""; good W1 "$name: Listy keeps running"; fi
    why=""
    if [ $code -ne 3 ]; then
        why="$(grep -cE "^SLOW" "$WORK/wander.txt") times slow"
        if grep -qE "^SLOW" "$WORK/wander.txt"; then
            bad W2 "$name: it always answers within 2 seconds"
            for f in "$OUT/wander-$n.log".sample*.txt; do [ -f "$f" ] && { echo "::group::$(basename "$f")"; busy "$f"; echo "::endgroup::"; }; done
            [ -z "$eyes" ] || sed -nE 's/^SLOW: ([0-9]+)\.[0-9]+ s .*asked at ([0-9]+).*/\1 \2/p' "$WORK/wander.txt" | head -6 | while read -r long asked; do
                for f in "$WORK"/look-*.txt; do
                    from="$(basename "$f" | cut -d- -f2)"
                    [ "$from" -ge $((asked - 5)) ] && [ "$from" -le $((asked + long)) ] || continue
                    echo "::group::looked at from $((from - asked)) s after it was asked, for 5 s"; busy "$f"; echo "::endgroup::"
                done
            done
        else why=""; good W2 "$name: it always answers within 2 seconds"; fi
        why="$(grep -E "^LOST" "$WORK/wander.txt" | head -2 | tr '\n' ' ')"
        if [ -n "$why" ]; then bad W3 "$name: nothing is lost beside the screen"; else good W3 "$name: nothing is lost beside the screen"; fi
        why="${before} → ${after} MB"
        if [ "${after:-9999}" -lt 900 ]; then good W4 "$name: its memory stays in bounds"; else bad W4 "$name: its memory stays in bounds"; fi
        why=""
        shot "wander-$n" 1100
    fi
    complained "$mine" "${took}m" > "$WORK/said.txt"
    echo "::group::what macOS said about it"; cat "$WORK/said.txt"; echo "::endgroup::"
    # (layoutSubtreeIfNeeded is SwiftUI's own: it makes a window as large as what's in it while that is being laid out. In the
    # debugger none of it is Listy's.)
    # What macOS wrote down when something was thrown in the middle of its own work. It goes on after that, but what was being
    # laid out is left half done, and SwiftUI takes every later change for one made while it's drawing.
    log show --last "${took}m" --style compact --predicate "processID == $mine AND (category == 'DisplayCycle' OR category == 'HIExceptions' OR eventMessage CONTAINS 'NSGenericException' OR eventMessage CONTAINS[c] 'uncaught exception' OR eventMessage CONTAINS 'An exception was thrown')" 2>/dev/null \
        | tail -n +2 | cut -c1-260 | head -90 > "$WORK/thrown.txt"
    if [ -s "$WORK/thrown.txt" ]; then echo "::group::thrown"; cat "$WORK/thrown.txt"; echo "::endgroup::"
        echo "just before that:"; at="$(head -1 "$WORK/thrown.txt" | cut -c12-19)"; awk -v at="$at" '$1 <= at' "$OUT/wander-$n.log" | tail -30; fi
    if [ -s "$WORK/who-threw.txt" ]; then echo "::group::who threw it"; cut -c1-170 "$WORK/who-threw.txt" | head -240; echo "::endgroup::"; fi
    why="$(grep -iE "Exception|cycle|view update|occurs multiple times|unsatisfiable" "$WORK/said.txt" | head -2 | tr '\n' ' ' | cut -c1-300)"
    [ -n "$why" ] || why="$(grep -iE "Exception" "$WORK/thrown.txt" | head -1 | cut -c1-300)"
    if [ -n "$why" ]; then
        bad W5 "$name: no complaints about how it draws"
        echo "::group::who it was"
        log show --last "${took}m" --style ndjson --backtrace --predicate "processID == $mine AND (messageType == fault OR subsystem == 'com.apple.runtime-issues')" 2>/dev/null \
            | python3 -I "$HERE/faults.py" log "$OUT/wander-$n.log" "$APP/Contents/MacOS/Listy"
        echo "::endgroup::"
    else good W5 "$name: no complaints about how it draws"; fi
    why=""
done 3<<'WAYS'
kitchen --demo-page today
tasks --demo-page orders --demo-tasks-view both --demo-year
desktop --demo-page today --demo-desk --demo-desk-view both --demo-printer --demo-receipt --demo-rails 2
cafe --demo-page orders --demo-tasks-view both --demo-rail-look cafe --demo-desk --demo-desk-view rail --demo-serve 4
list --demo-page today --demo-desk --demo-desk-view notes --demo-notes-style list --demo-printer
evening --demo-page calendar --demo-rail-look evening --demo-desk --demo-desk-view rail --demo-appearance dark
setup --demo-page today --demo-onboarding
settings --demo-page today --demo-settings general --demo-desk --demo-desk-view both
WAYS
APP="$whole"; LOAD=""
