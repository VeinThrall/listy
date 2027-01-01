# Someone who has no idea what Listy is clicks, types, drags and scrolls at random, for minutes, in every room. Listy has to go
# on running, answer within 2 seconds, keep its paper on the screen and its memory in bounds, and macOS mustn't have
# anything to say about how it draws. Each run walks another way, and says with which seed.
#   "wander seed=123 way=desktop walk=600": that walk again, only on the desktop, for 600 seconds.
#   "wander debug=1": also, in the debugger, who it was that laid out a window in the middle of laying it out, or changed
#   something while it was being drawn. Names of Listy's functions need an app built for the walk (without "from").
#   Not part of "all": with every way below it takes about 40 minutes.
case " $PARTS " in *" wander "*) ;; *) return 0 ;; esac
# given NAME OTHERWISE: what was asked for.
given() { local v; v="$(sed -nE "s/.* $1=([^ ]+) .*/\1/p" <<< " $PARTS ")"; echo "${v:-$2}"; }
SEED="$(given seed "${GITHUB_RUN_ID:-1}")"; WALK="$(given walk 240)"; WAY="$(given way "")"
memory() { ps -o rss= -p "$1" 2>/dev/null | awk '{ print int($1 / 1024) }'; }
# What macOS and SwiftUI complained about while that copy of Listy ran, each once, with how often.
complaints() {
    log show --last "$2" --style compact --predicate "processID == $1 AND (messageType == fault OR subsystem == 'com.apple.runtime-issues' OR eventMessage CONTAINS[c] 'AttributeGraph' OR eventMessage CONTAINS[c] 'occurs multiple times' OR eventMessage CONTAINS[c] 'view update' OR eventMessage CONTAINS[c] 'layoutSubtree' OR eventMessage CONTAINS[c] 'unsatisfiable')" 2>/dev/null \
        | tail -n +2 | sed -E 's/^[0-9-]+ [0-9:.]+ +//; s/Listy\[[0-9:a-f]+\]//; s/0x[0-9a-f]+/0x…/g; s/[0-9]{3,}/#/g' | cut -c1-260 | sort | uniq -c | sort -rn | head -25
}
# What a sample says Listy was busy with: Listy's own functions on the main thread, and what they all ended in. The number in
# front is in how many of the pictures (one each millisecond) it was there. The whole tree is too wide and too long to print.
busy() {
    grep -m1 -E "^ +[0-9]+ Thread_" "$1"
    echo "Listy's own:"
    awk '/^ +[0-9]+ Thread_/ { n++ } n > 1 || /^Total number/ { exit } /\(in Listy\)/' "$1" \
        | sed -E 's/^[^0-9]*([0-9]+) +/\1 /; s/  \[0x[0-9a-f,x.]+\]//' | sort -rn | awk '!seen[$0]++' | head -45 | cut -c1-260
    echo "All of it ended in:"
    grep -A25 "^Sort by top of stack" "$1" | tail -n +2 | cut -c1-160
}
n=0
while read -r name args <&3; do
    n=$((n + 1))
    [ -z "$WAY" ] || [ "$WAY" = "$name" ] || continue
    walk=$((SEED + n * 1009))
    # shellcheck disable=SC2086
    try W0 "$name: it opens" start $args
    before="$(memory "$PID")"; began=$(date +%s); mine="$PID"
    if [ -n "$(given debug "")" ]; then
        { echo 'breakpoint set -n _NSDetectedLayoutRecursion -G true -C "bt 90"'; echo 'breakpoint set -n _os_log_fault_impl -G true -C "bt 90"'; echo continue; sleep $((WALK + 40)); } \
            | lldb -p "$PID" > "$WORK/debug.txt" 2>&1 &
        sleep 12
    fi
    hand wander "$WALK" "$walk" "$OUT/wander-$n.log" > "$WORK/wander.txt" 2>&1; code=$?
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
        else why=""; good W2 "$name: it always answers within 2 seconds"; fi
        why="$(grep -E "^LOST" "$WORK/wander.txt" | head -2 | tr '\n' ' ')"
        if [ -n "$why" ]; then bad W3 "$name: nothing is lost beside the screen"; else good W3 "$name: nothing is lost beside the screen"; fi
        why="${before} → ${after} MB"
        if [ "${after:-0}" -lt 900 ]; then good W4 "$name: its memory stays in bounds"; else bad W4 "$name: its memory stays in bounds"; fi
        why=""
        shot "wander-$n" 1100
    fi
    if [ -s "$WORK/debug.txt" ]; then
        echo "::group::in the debugger"; head -12 "$WORK/debug.txt" | cut -c1-200; python3 -I "$HERE/faults.py" debugger < "$WORK/debug.txt"; echo "::endgroup::"; : > "$WORK/debug.txt"
    fi
    complaints "$mine" "${took}m" > "$WORK/said.txt"
    echo "::group::what macOS said about it"; cat "$WORK/said.txt"; echo "::endgroup::"
    # (layoutSubtreeIfNeeded is SwiftUI's own: it makes a window as large as what's in it while that is being laid out. In the
    # debugger none of it is Listy's.)
    why="$(grep -iE "cycle|view update|occurs multiple times|unsatisfiable" "$WORK/said.txt" | head -2 | tr '\n' ' ' | cut -c1-300)"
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
