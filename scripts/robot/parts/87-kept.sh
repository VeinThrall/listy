# Paper that goes away through a choice in its own right-click menu goes for good. macOS keeps every menu that another program has
# read (its table for VoiceOver does), and what's in it, so here the menus are only used with the mouse and the keyboard. The same
# again with the menus read says how much that is.
. "$HERE/desk.sh"
# kinds: how many sheets of paper, menus and windows are in its memory, and how much it takes.
kinds() { sudo heap "$PID" 2>/dev/null | awk '/Listy.HeldSheet>/ { h += $1 } /_NSMenuImpl/ { m += $1 } /NotePanel/ { p += $1 } END { printf "%d sheets %d menus %d windows ", h, m, p }'; sudo vmmap --summary "$PID" 2>/dev/null | awk '/^Physical footprint:/ { print $3; exit }'; }
n="Listy note: Buy index cards"
blind() { # X Y WORD WORD WORD: with the keyboard only
    hand rightat "$1" "$2"; sleep 0.8; shift 2
    local w; for w in "${@:1:$#-1}"; do hand type "$w"; sleep 0.4; hand key right; sleep 0.5; done
    hand type "${!#}"; sleep 0.4; hand key return; sleep 0.8; }
list() { if [ "$how" = read ]; then on "$n" "Buy index cards" "On your desktop" "Notes" "One list"; else blind $note "On your desktop" "Notes" "One list"; fi; up "Listy list" && sleep 0.5
    if [ "$how" = read ]; then on "Listy list" "To do" "On your desktop" "Notes" "One each"; else blind $paper "On your desktop" "Notes" "One each"; fi; up "$n" && sleep 0.5; }
# (The places come from a Listy of their own: once anything has been read, macOS keeps its table for as long as Listy is open.)
desk --demo-desk --demo-desk-view both --demo-printer
note="$(middle "$n" "Buy index cards")"
on "$n" "Buy index cards" "On your desktop" "Notes" "One list"; up "Listy list"; sleep 0.5; paper="$(middle "Listy list" "To do")"
echo "note at $note, list at $paper"
for how in blind read; do
    desk --demo-desk --demo-desk-view both --demo-printer
    for _ in 1 2 3; do list; done; sleep 7
    a="$(kinds)"; lost=0
    for _ in $(seq 1 8); do list || lost=$((lost + 1)); done; sleep 7; b="$(kinds)"
    echo "KEPT $how ($lost lost): $a, then $b"
    if [ "$how" = blind ]; then
        for m in $(sudo heap "$PID" --addresses='_NSMenuImpl' 2>/dev/null | grep -oE "^0x[0-9a-f]+" | tail -40 | awk 'NR % 13 == 0'); do echo "TRACE $m"; sudo leaks "$PID" --traceTree="$m" 2>/dev/null | cut -c1-230 | grep -v "^$" | sed -n 7,40p; done
    fi
    try U1 "$how: every switch works" is "$lost" 0
    [ "$how" = read ] || try U1 "no paper is kept ($a, then $b)" test "$(echo "$b" | awk '{ print $1 }')" -le "$(($(echo "$a" | awk '{ print $1 }') + 14))"
done
