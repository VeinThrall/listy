# Hours of use in a quarter of an hour: the same things again and again, without opening Listy anew. Nothing may pile up.
. "$HERE/desk.sh"
# memory: what Listy takes, in kilobytes.
memory() { sudo vmmap --summary "$PID" 2>/dev/null | awk '/^Physical footprint:/ { v = $3; u = substr(v, length(v)); n = v + 0; print int(u == "G" ? n * 1048576 : u == "M" ? n * 1024 : n); exit }'; }
# things FILE: how many there are of everything that's in its memory.
things() { sudo heap "$PID" 2>/dev/null | awk '$1 ~ /^[0-9]+$/ && $2 ~ /^[0-9]+$/ { n = $1; $1 = $2 = $3 = ""; c[$0] += n } END { for (k in c) print c[k] "\t" k }' > "$1"; }
many() { awk -F'\t' -v w="$1" '$2 ~ w { n += $1 } END { print n + 0 }' "$2"; }
# over WHAT TIMES COMMAND…: does it three times to warm up, and then that many times more, and says what's come on top.
over() {
    local what="$1" times="$2" i lost=0 before after; shift 2
    for i in 1 2 3; do "$@" > /dev/null 2> "$WORK/why.txt" || say "  (getting warm, $what: $(tail -1 "$WORK/why.txt"))"; done; sleep 7
    before="$(memory)"; things "$WORK/before.txt"
    for i in $(seq 1 "$times"); do "$@" > /dev/null 2> "$WORK/why.txt" || { lost=$((lost + 1)); tail -1 "$WORK/why.txt"; }; done; sleep 7
    after="$(memory)"; things "$WORK/after.txt"
    say "  $what, $times times ($lost didn't work): memory $before, then $after KB"
    awk -F'\t' 'NR == FNR { b[$2] = $1; next } $1 - b[$2] >= '"$times"' { print $1 - b[$2], "more:", $2 }' "$WORK/before.txt" "$WORK/after.txt" | sort -rn > "$WORK/more.txt"
    head -6 "$WORK/more.txt"; grep -E "Listy|Hosting|NSMenu|Panel" "$WORK/more.txt" | head -12
    try U1 "$what: it works every time" test "$lost" -eq 0
    # (Two more once in a while, that stay two through the next dozen rounds, are no pile. One left behind each round is.)
    try U1 "$what: no windows pile up ($(many NotePanel "$WORK/before.txt"), then $(many NotePanel "$WORK/after.txt"))" test "$(many NotePanel "$WORK/after.txt")" -lt "$(($(many NotePanel "$WORK/before.txt") + times / 2))"
    try U1 "$what: nor memory" test "$((after - before))" -lt "$((8000 + times * ${each:-200}))"
}
# (Right after it has started for the first time, a fresh Mac still has things to do for it: up to three times ten seconds.)
rest() {
    local a b i; for i in 1 2 3; do
        a="$(ps -o cputime= -p "$PID" | awk -F'[:.]' '{ print ($1 * 60 + $2) * 100 + $3 }')"; sleep 10
        b="$(ps -o cputime= -p "$PID" | awk -F'[:.]' '{ print ($1 * 60 + $2) * 100 + $3 }')"
        [ $((b - a)) -lt 60 ] && break; say "  ($((b - a)) hundredths of a second in the first $((i * 10)) seconds)"
    done
    try U2 "at rest it does next to nothing ($((b - a)) hundredths of a second in ten)" test $((b - a)) -lt 60
}
undo() { there "~Undo" 8 --in "Listy: Undo" && hand press --in "Listy: Undo" --role button "~Undo"; }
s="Listy spike"; base="Drag the base to move the spike"; r="Listy rail"; n="Listy note: Buy index cards"; p="Listy receipt printer"

desk --demo-desk --demo-desk-view both --demo-printer
rest
burns() { hand click --in "$n" "Done" && undo && up "$n" && sleep 1; }
over "a note burned and brought back" 12 burns
ticks() { hand click --in "$r" --by "~Business Case Analysis, due" --role button "Done" && undo && there "~Business Case Analysis, due" 6 --in "$r" && sleep 1; }
over "a ticket ticked and brought back" 12 ticks
views() { on "$s" "$base" "On your desktop" "Rail" && away "$n" && on "$s" "$base" "On your desktop" "Both" && up "$n" && sleep 0.5; }
over "the notes gone and back" 10 views
list() { on "$n" "Buy index cards" "On your desktop" "Notes" "One list" && up "Listy list" && sleep 0.5 && on "Listy list" "To do" "On your desktop" "Notes" "One each" && up "$n" && sleep 0.5; }
# (SwiftUI keeps paper whose own right-click menu was used: its menu and that menu's helper hold on to each other, out of
# Listy's reach. That's about 1.3 MB each time here. Seen with `leaks --traceTree`, also when no other program reads the menus.)
each=1700; over "one list and back" 8 list; each=200
looks() { on "$s" "$base" "On your desktop" "Rail look" "Pastry case" && sleep 1.5 && on "$s" "$base" "On your desktop" "Rail look" "Kitchen" && sleep 1.5; }
over "another look and back" 8 looks
# (Taken back while it's in the fire: the fire goes on, and the ticket hangs on the rail again.
# The Undo slip stays for six seconds: where the spike is has to be known before.
# On a slow Mac it can be gone before the robot gets there. That ticket is burned for good, as it should be, and the next one is taken.)
burnt() {
    local at from t took; read -r -a at <<< "$(middle "$s" "$base")"
    for t in "Business Case Analysis" "Data Privacy Notice form" "Group case presentation" "Reflection Journal: Week 10"; do
        there "~$t, due" 1 --in "$r" || continue
        hand click --in "$r" --by "~$t, due" --role button "Done" || return 1; from="$(date +%s)"
        there "~Undo" 5 --in "Listy: Undo" || { echo "no Undo slip for $t, $(($(date +%s) - from)) s after the tick" >&2; return 1; }
        pick "${at[@]}" "Burn now" || { echo "no Burn now for $t: $(tail -1 "$WORK/why.txt")" >&2; return 1; }
        if hand press --in "Listy: Undo" --role button "~Undo"; then
            there "~$t, due" 6 --in "$r" && sleep 5 && return 0
            echo "$t didn't come back, $(($(date +%s) - from)) s after the tick" >&2; return 1
        fi
        took=$(($(date +%s) - from)); echo "$t: the slip was gone after $took s" >> "$WORK/late.txt"
        # (Counted from when the click was over, in whole seconds.)
        [ "$took" -ge 5 ] || { echo "the Undo slip went too early for $t, $took s after the tick" >&2; return 1; }
    done
    echo "no ticket left to try" >&2; return 1
}
: > "$WORK/late.txt"
over "a ticket taken back out of the fire" 6 burnt
sed 's/^/  (/; s/$/)/' "$WORK/late.txt"
# (From a menu on the paper that goes away with it.)
bymenu() { on "$n" "Buy index cards" "Done" && undo && up "$n" && sleep 1; }
over "a note done from its own menu, and brought back" 8 bymenu
receipt() { hand click "What did you do?" && hand type "Nap" && hand key return && sleep 1 && read -r -a w <<< "$(win "$p")" && pick $((w[0] + 121)) $((w[1] + 158)) "Rip it off" && sleep 1.2 && read -r -a c <<< "$(win "~Listy receipt 1")" ; local k; k="$(hand windows | grep -oE "Listy receipt [0-9]+" | head -1)"; [ -n "$k" ] && read -r -a c <<< "$(win "$k")" && pick $((c[0] + c[2] / 2)) $((c[1] + 150)) "Throw away" && away "$k"; }
over "a receipt printed, ripped off and thrown away" 8 receipt
card() { hand click --in "$r" --role menubutton --by "~Quiz 4: Ratio Analysis, due" "More" && sleep 0.7 && hand choose "Details" && sleep 1 && hand key esc && sleep 0.8; }
over "a card opened and closed" 10 card
peek() { hand key ctrl+alt+space && there "Quick bar" 4 && hand key esc && sleep 0.8; }
over "the quick bar up and down" 12 peek
bar() { hand status && sleep 0.8 && hand key esc && sleep 0.5; }
over "the menu bar's ticket opened and closed" 12 bar
rest
try U2 "Listy keeps running" alive
shot long-end
