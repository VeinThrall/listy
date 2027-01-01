# 118 notes on the desktop, and the ✓ of the one on top clicked, again and again: each click counts, also on a Mac that's busy.
# (Once one didn't: [U8] in 84-crowd.sh. When it happens this says where macOS sent the click, and whether a second one works.)
. "$HERE/desk.sh"
topmost() { hand windows | grep -oE "Listy note: .*" | head -1; }
# burned HOW_MANY SECONDS
burned() { local end=$((SECONDS + $2)); while [ "$(events "desk note burned")" -lt "$1" ]; do [ $SECONDS -lt $end ] || return 1; sleep 0.25; done; }
for round in $(seq 1 "${ROUNDS:-4}"); do
    desk --demo-year --demo-desk --demo-desk-view notes --demo-desk-count 0
    sleep 2
    for i in 1 2 3 4 5 6; do
        # (The Undo slip of the one before can lie over the next ✓.)
        for _ in $(seq 1 60); do [ -z "$(win "Listy: Undo")" ] && break; sleep 0.25; done
        top="$(topmost)"; at="$(middle "$top" "Done")"; was="$(events "desk note burned")"
        [ -n "$at" ] || { bad U9 "$round.$i: “${top}” has a ✓"; continue; }
        hand heard 4 > "$WORK/heard.txt" 2>&1 & ear=$!
        # shellcheck disable=SC2086
        hand under 4 $at > "$WORK/under.txt" 2>&1 & eye=$!
        sleep 1
        # shellcheck disable=SC2086
        hand clickat $at
        if burned $((was + 1)) 8; then good U9 "$round.$i: a click on the ✓ of “${top}” counts"
        else
            bad U9 "$round.$i: a click on the ✓ of “${top}” counts"
            echo "##[group]what came of the click at $at"; cat "$WORK/heard.txt"; echo "--"; cat "$WORK/under.txt"; echo "--"; tail -12 "$EVENTS"; echo "##[endgroup]"
            # shellcheck disable=SC2086
            hand clickat $at
            burned $((was + 1)) 8 && say "  (the second click counts)" || say "  (the second click doesn't either)"
        fi
        wait "$ear" "$eye" 2>/dev/null
    done
done
try U9 "Listy keeps running" alive
