# Everything at once, in an order nobody planned: ticks, Undo, drags, another rail, another look, in quick succession. After
# each dozen: Listy answers, every paper can be reached, and exactly the tasks that were ticked are gone.
. "$HERE/desk.sh"
s="Listy spike"; base="Drag the base to move the spike"; r="Listy rail"
notes() { hand windows | grep -oE "Listy note: .*"; }
any() { local all; all="$(cat)"; [ -n "$all" ] && echo "$all" | sed -n "$((RANDOM % $(echo "$all" | wc -l) + 1))p"; }
far() { echo $((RANDOM % ($1 * 2) - $1)); }
# The middle of any Done on the rail that's on the screen.
box() { hand names --in "$r" --role button "Done" | sed -E 's/^[^0-9-]*(-?[0-9]+),(-?[0-9]+) ([0-9]+)x([0-9]+).*/\1 \2 \3 \4/' | awk '$1 > 0 && $1 < 1890 && $2 > 30 && $2 < 1040 { print int($1 + $3 / 2), int($2 + $4 / 2) }' | any; }
step() {
    local what=$((RANDOM % 20)) n at
    case $what in
    0|1|2|3|4|5) at="$(box)"; [ -n "$at" ] && { echo "tick at $at"; hand clickat $at; } ;;
    6|7|8) n="$(notes | any)"; [ -n "$n" ] && { echo "done: $n"; hand click --in "$n" "Done"; } ;;
    9|10|11) hand press --in "Listy: Undo" --role button "~Undo" 2>/dev/null && { undone=$((undone + 1)); echo "undo"; } ;;
    12|13) n="$(notes | any)"; [ -n "$n" ] && { echo "carry $n"; hand drag --in "$n" "${n#Listy note: }" "$(far 400)" "$(far 300)" 0.3; } ;;
    14) echo "carry the rail"; hand drag "Drag to move the rail" "$(far 200)" "$(far 300)" 0.3 ;;
    15) echo "pull the rail"; hand drag "Right end of the rail" "$(far 300)" 0 0.3 ;;
    16) echo "the cord"; hand click "Number of rails" ;;
    17) n="$(printf 'Sticky notes\nRail\nBoth\nBoth' | any)"; echo "show $n"; on "$s" "$base" "On your desktop" "$n" ;;
    18) n="$(printf "Corner café\nGreen kitchen\nPastry case\nEvening café\nKitchen\nChef's board" | any)"; echo "look $n"; on "$s" "$base" "On your desktop" "Rail look" "$n" ;;
    19) echo "burn"; on "$s" "$base" "Burn now" ;;
    esac
}
# Once the whole screen went white and stayed so, also with Listy opened again. This says at which step, and what macOS says about it.
white() {
    screencapture -x "$WORK/w.png" && sips -z 4 4 -s format bmp "$WORK/w.png" --out "$WORK/w.bmp" > /dev/null 2>&1 || return 1
    [ -z "$(tail -c 40 "$WORK/w.bmp" | xxd -p | tr -d 'f\n')" ]
}
asked=""
watch() {
    [ -z "$asked" ] && white || return 0
    asked=1; echo "WHITE after: $1"
    echo "##[group]what macOS says"
    ps -Ao pid,pcpu,rss,etime,comm | grep -E "WindowServer|Listy|Dock|WindowManager|screencapture" | grep -v grep
    ls -lt /Library/Logs/DiagnosticReports "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | head -12
    /usr/bin/log show --last 90s --style compact --predicate 'process == "WindowServer" OR (process == "Listy" AND messageType >= 16)' 2>/dev/null | grep -v "^Timestamp" | cut -c1-260 | tail -150
    echo "##[endgroup]"
    sleep 15; white && echo "WHITE still, after 15 s" || echo "NOT WHITE any more, after 15 s"
    kill -STOP "$PID"; sleep 2; white && echo "WHITE with Listy paused"; kill -CONT "$PID"
}
left() { on "$s" "$base" "On your desktop" "Sticky notes" && sleep 1.5; notes | wc -l | tr -d ' '; }
# ("mixed seed33" takes that one only. Three fit in a run's hour.)
only="$(echo "$PARTS" | grep -oE "seed[0-9]+" | tr -d 'a-z' | tr '\n' ' ')"
for seed in ${only:-11 22 33}; do
    RANDOM=$seed; undone=0
    desk --demo-desk --demo-desk-view both --demo-desk-count 0 --demo-spike 2 --demo-printer
    first="$(left)"
    say "  (seed $seed, $first tasks)"
    notes | sort > "$WORK/first.txt"
    on "$(notes | head -1)" "$(notes | head -1 | sed 's/^Listy note: //')" "On your desktop" "Both"; sleep 1
    for round in 1 2 3; do
        for _ in $(seq 1 12); do step > "$WORK/said.txt"; cat "$WORK/said.txt"; watch "$(cat "$WORK/said.txt")"; done
        sleep 8
        try U3 "$seed, round $round: Listy keeps running" alive || break
        t0="$(date +%s)"; hand find "$base" > /dev/null; t1="$(date +%s)"
        try U3 "$seed, round $round: and answers ($((t1 - t0)) s)" test $((t1 - t0)) -le 4
        ticked=$(($(events "desk ticket spiked") + $(events "desk note burned")))
        shot "mixed-$seed-$round"
        hand windows | awk '/Listy/ { $1 = ""; print }' | sort | uniq -c
        now="$(left)"
        try U3 "$seed, round $round: $ticked ticked and $undone brought back, so $((first - ticked + undone)) are left" is "$now" "$((first - ticked + undone))"
        notes | sort | comm -3 "$WORK/first.txt" -
        try U3 "$seed, round $round: no note twice" is "$(notes | sort | uniq -d)" ""
        on "$s" "$base" "On your desktop" "Both"; sleep 1
    done
done
