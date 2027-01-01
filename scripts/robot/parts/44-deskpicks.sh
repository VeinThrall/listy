# What you pick in a right-click menu on the desktop is picked, every time: right after something else changed, and with the menu open
# while the minute turns (the printer's clock and the notes' times are drawn again then). Twice in many runs a pick did nothing.
. "$HERE/desk.sh"
times="$(sed -nE 's/.* times=([0-9]+) .*/\1/p' <<< " $PARTS ")"
desk --demo-desk --demo-desk-view notes --demo-desk-count 4 --demo-printer
n="Listy note: Buy index cards"
up "$n"
# picked WHAT TO-CHECK… -- X Y ITEM…: picks it, and looks whether it came. When it didn't: where the click went, and what's checked in the menu.
picked() {
    local what="$1" check=(); shift
    while [ "$1" != -- ]; do check+=("$1"); shift; done; shift
    local x="$1" y="$2"; shift 2
    hand heard 90 > "$WORK/heard.txt" 2>&1 & local ear=$!
    rm -f "$WORK/menus.txt"; local from; from="$(date +%T)"
    hand rightat "$x" "$y"; sleep 0.8
    hand ${hold:+--pause "$hold"} choose "$@" > "$WORK/menus.txt" 2>&1 || hand key esc esc
    local clicked; clicked="$(date +%T)"
    sleep 0.6
    if "${check[@]}" 2>/dev/null; then good 78 "$what"; else
        bad 78 "$what"
        echo "##[group]opened at $from, clicked by $clicked"; cat "$WORK/menus.txt"; echo "--"; cat "$WORK/heard.txt"; echo "--"; hand windows; echo "--"; tail -15 "$EVENTS"; echo "##[endgroup]"
        hand rightat "$x" "$y"; sleep 0.8; shot "after-$failed" 1100; hand key esc esc; sleep 0.5
        # Once more, the same.
        hand rightat "$x" "$y"; sleep 0.8; hand choose "$@"; sleep 0.6
        "${check[@]}" 2>/dev/null && say "  (the second time it works)" || say "  (not the second time either)"
    fi
    kill "$ear" 2>/dev/null; wait "$ear" 2>/dev/null
}
# turn: waits until a few seconds before the minute turns.
turn() { local s; s="$(date +%S)"; s="${s#0}"; [ "$s" -gt 50 ] && s=$((s - 60)); sleep $((50 - s)); }
for i in $(seq 1 "${times:-6}"); do
    picked "$i: Off, from the printer" away "~Listy note:" -- 130 90 "On your desktop" "Off"
    picked "$i: notes, from the printer" up "$n" -- 130 90 "On your desktop" "Sticky notes"
    at="$(middle "$n" "Buy index cards")"
    # shellcheck disable=SC2086
    picked "$i: both, from a note" up "Listy rail" -- $at "On your desktop" "Both"
    at="$(middle "$n" "Buy index cards")"
    # shellcheck disable=SC2086
    picked "$i: notes, from a note" away "Listy rail" -- $at "On your desktop" "Sticky notes"
done
hold=14
for i in 1 2; do
    turn; picked "the minute turns, $i: Off, from the printer" away "~Listy note:" -- 130 90 "On your desktop" "Off"
    turn; picked "the minute turns, $i: notes, from the printer" up "$n" -- 130 90 "On your desktop" "Sticky notes"
    at="$(middle "$n" "Buy index cards")"
    # shellcheck disable=SC2086
    turn; picked "the minute turns, $i: both, from a note" up "Listy rail" -- $at "On your desktop" "Both"
    at="$(middle "$n" "Buy index cards")"
    # shellcheck disable=SC2086
    turn; picked "the minute turns, $i: notes, from a note" away "Listy rail" -- $at "On your desktop" "Sticky notes"
done
hold=""
try 78 "Listy keeps running" alive
quit
