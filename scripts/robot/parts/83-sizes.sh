# A screen that changes its size while paper is on it: another one beside the Mac's, and one that has the menu bar itself.
. "$HERE/desk.sh"
clang -fobjc-arc -framework AppKit "$HERE/screens.m" -o "$WORK/screens" 2>&1 | grep -i error
n="Listy note: Buy index cards"; all=("$n" "Listy rail" "Listy spike" "Listy receipt printer")
where() { for w in "${all[@]}"; do echo "$w: $(win "$w")"; done; }
shows() { local a; read -r -a a <<< "$1"; [ "${#a[@]}" -ge 4 ] || { echo "it isn't there" >&2; return 1; }
    # Its middle, across, is on a screen, and so is its upper part.
    local x=$((a[0] + a[2] / 2)) y=$((a[1] + 60)) q
    while read -r -a q; do [ "$x" -ge "${q[0]}" ] && [ "$x" -lt $((q[0] + q[2])) ] && [ "$y" -ge "${q[1]}" ] && [ "$y" -lt $((q[1] + q[3] - 20)) ] && return 0; done < <("$WORK/screens" list)
    echo "it's at “$1”" >&2; return 1; }
for kind in "" main; do
    for to in "1280 800" "1024 640"; do
        k="${kind:-beside} $to"
        # shellcheck disable=SC2086
        "$WORK/screens" second 1920 1080 $to $kind > "$WORK/screens.txt" 2>&1 & SCREEN=$!
        sleep 5; cat "$WORK/screens.txt"; kill -0 $SCREEN 2>/dev/null || { say "  (no second screen on this Mac)"; continue; }
        desk --demo-desk --demo-desk-view both --demo-printer --demo-rails 2
        if [ -z "$kind" ]; then
            hand drag --in "$n" "Buy index cards" 1450 500 1.2; sleep 0.8
            hand drag "Drag to move the rail" 2000 -300 1.2; sleep 0.8
            hand drag "Drag the base to move the spike" 1750 0 1.2; sleep 0.8
        else
            hand drag "Drag the base to move the spike" 60 0 0.6; sleep 0.8
            hand drag "Drag to move the rail" 200 -100 0.8; sleep 0.8
        fi
        where > "$WORK/places.txt"; cat "$WORK/places.txt"
        kill -USR1 $SCREEN; sleep 9; tail -3 "$WORK/screens.txt"; where; shot "sizes-${k// /-}"
        try U7 "$k: Listy keeps running" alive
        for w in "${all[@]}"; do try U7 "$k: “${w}” shows" shows "$(win "$w")"; done
        was="$(events "desk ticket spiked")"; hand click --in "Listy rail" --by "~Business Case Analysis, due" --role button "Done"; sleep 2.5
        try U7 "$k: a tick counts" test "$(events "desk ticket spiked")" -gt "$was"
        kill -USR1 $SCREEN; sleep 9; tail -3 "$WORK/screens.txt"; where; shot "sizes-${k// /-}-back"
        for w in "${all[@]}"; do try U7 "$k and back: “${w}” shows" shows "$(win "$w")"; done
        for w in "${all[@]}"; do try U7 "$k and back: “${w}” is where it was" near "$(sed -n "s/^$w: //p" "$WORK/places.txt")" "$(win "$w")" 4; done
        try U7 "$k and back: the rail is as long as it was" is "$(win "Listy rail" | cut -d' ' -f3)" "$(sed -n "s/^Listy rail: //p" "$WORK/places.txt" | cut -d' ' -f3)"
        kill $SCREEN; wait $SCREEN 2>/dev/null; sleep 3; where
        try U7 "$k, unplugged: Listy keeps running" alive
        for w in "${all[@]}"; do try U7 "$k, unplugged: “${w}” shows" shows "$(win "$w")"; done
    done
done
