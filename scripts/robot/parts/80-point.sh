# For measuring only (with "waits"): the pointer goes over everything that can be clicked, on every page, and nothing may make
# the window wait.
if [ -n "$WAITS" ]; then
    ./scripts/usual-mac.sh
    sweep() {
        : > "$EVENTS"; heard=0
        hand sweep "$EVENTS" > "$WORK/swept.txt"; sleep 0.6
        say "  pointed at $(cat "$WORK/swept.txt") things: $1"
        grep -B1 "^SLOW" "$EVENTS" | grep "^AT" | sort | uniq -c | sort -rn | head -40
    }
    for look in kitchen cafe; do
        start --demo-page today --demo-rail-look "$look"
        for n in 1 2 3 4 5 6; do hand key "cmd+$n"; sleep 1.5; sweep "$look, page $n"; done
        hand key cmd+,; sleep 1.5; sweep "$look, Settings"
    done
fi
