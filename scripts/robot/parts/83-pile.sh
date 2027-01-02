# 118 notes on the desktop, and the ✓ of the one on top clicked, again and again: each click counts, also on a Mac that's busy.
# (Once one didn't: [U8] in 84-crowd.sh. When it happens this says where macOS sent the click, and whether a second one works.)
. "$HERE/desk.sh"
topmost() { hand windows | grep -oE "Listy note: .*" | head -1; }
# burned HOW_MANY SECONDS
burned() { local end=$((SECONDS + $2)); while [ "$(events "desk note burned")" -lt "$1" ]; do [ $SECONDS -lt $end ] || return 1; sleep 0.25; done; }
# "pile starts=2": only that often. The very first click on a fresh Mac is the one that's easily lost.
starts="$(sed -nE 's/.* starts=([0-9]+) .*/\1/p' <<< " $PARTS ")"
for round in $(seq 1 "${starts:-8}"); do
    desk --demo-year --demo-desk --demo-desk-view notes --demo-desk-count 0 --demo-printer
    try U9 "$round: all the notes come up" pile 118
    sleep 4; shot pile 300
    for i in 1 2 3; do
        # (The Undo slip of the one before can lie over the next ✓, and that one's window is there a moment longer.)
        for _ in $(seq 1 60); do [ -z "$(win "Listy: Undo")" ] && break; sleep 0.25; done
        top="$(topmost)"; at="$(middle "$top" "Done")"; was="$(events "desk note burned")"
        [ -n "$at" ] || { bad U9 "$round.$i: “${top}” has a ✓"; continue; }
        hand heard 9 > "$WORK/heard.txt" 2>&1 & ear=$!
        # shellcheck disable=SC2086
        hand under 9 $at > "$WORK/under.txt" 2>&1 & eye=$!
        sleep 1
        # Looked for again and clicked at once (that keeps Listy busy for seconds, with so many), and then only clicked.
        : > "$EVENTS"; was=0
        # shellcheck disable=SC2086
        if [ $i -lt 3 ]; then hand click --in "$top" "Done"; else hand clickat $at; fi
        if burned $((was + 1)) 8; then good U9 "$round.$i: a click on the ✓ of “${top}” counts"
            [ "$round.$i" != 1.1 ] || { echo "##[group]the very first"; cat "$WORK/heard.txt"; head -60 "$EVENTS"; echo "##[endgroup]"; }
        else
            bad U9 "$round.$i: a click on the ✓ of “${top}” counts"
            echo "##[group]what came of the click at $at"; cat "$WORK/heard.txt"; echo "--"; cat "$WORK/under.txt"; echo "--"; tail -60 "$EVENTS"; echo "##[endgroup]"
            # shellcheck disable=SC2086
            hand clickat $at
            burned $((was + 1)) 8 && say "  (the second click counts)" || say "  (the second click doesn't either)"
        fi
        kill "$ear" "$eye" 2>/dev/null; wait "$ear" "$eye" 2>/dev/null
        # (Its window is there a moment longer than the note.)
        for _ in $(seq 1 20); do [ "$(topmost)" = "$top" ] || break; sleep 0.25; done
    done
done
try U9 "Listy keeps running" alive
