# The steps before the whole screen went white once (1 Jan 2027, "mixed", seed 33), in the same order, a few times over.
. "$HERE/desk.sh"
s="Listy spike"; base="Drag the base to move the spike"; r="Listy rail"
n() { hand "$1" --in "Listy note: $2" "${@:3}" 2> /dev/null; }
did() { echo "$1"; watch "$1"; }
tick() { # the ticket at that place on the rail
    local at; at="$(hand names --in "$r" --role button "Done" | sed -E 's/^[^0-9-]*(-?[0-9]+),(-?[0-9]+) ([0-9]+)x([0-9]+).*/\1 \2 \3 \4/' | awk '$1 > 0 && $1 < 1890 { print int($1 + $3 / 2), int($2 + $4 / 2) }' | sed -n "$1p")"
    # shellcheck disable=SC2086
    [ -n "$at" ] && hand clickat $at; did "tick at $at"; }
for round in 1 2 3 4 5 6; do
    desk --demo-desk --demo-desk-view both --demo-desk-count 0 --demo-spike 2 --demo-printer
    on "$s" "$base" "On your desktop" "Both"; for _ in 1 2 3 4; do tick 1; done
    hand click "Number of rails"; did "the cord"
    tick 1; n click "Print NSTP waiver" "Done"; did "done: Print NSTP waiver"; tick 2
    n drag "Email Ms. Reyes" "Email Ms. Reyes" 260 -160 0.3; did "carry Email Ms. Reyes"
    on "$s" "$base" "Burn now"; did burn; on "$s" "$base" "Burn now"; did "burn again"
    n click "Email Ms. Reyes" "Done"; did "done: Email Ms. Reyes"; tick 3
    on "$s" "$base" "On your desktop" "Both"; did "show Both"
    n drag "Buy index cards" "Buy index cards" 200 -280 0.3; did "carry Buy index cards"
    on "$s" "$base" "On your desktop" "Rail look" "Chef's board"; did "look Chef's board"
    sleep 8; watch "waiting"
    try U3 "$round: Listy keeps running" alive || break
    try U3 "$round: the screen isn't white" is "$asked" ""
    [ -z "$asked" ] || break
done
shot white-end
