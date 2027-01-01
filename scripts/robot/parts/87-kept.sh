# Finding out: what keeps the paper that goes away from its own menu, and whether a pick in a menu is ever lost.
. "$HERE/desk.sh"
memory() { sudo vmmap --summary "$PID" 2>/dev/null | awk '/^Physical footprint:/ { print $3; exit }'; }
many() { sudo heap "$PID" 2>/dev/null | grep -c . > /dev/null; sudo heap "$PID" 2>/dev/null | awk -v w="$1" '$0 ~ w { n += $1 } END { print n + 0 }'; }
s="Listy spike"; base="Drag the base to move the spike"; n="Listy note: Buy index cards"
list() { on "$n" "Buy index cards" "On your desktop" "Notes" "One list" && up "Listy list" && sleep 0.5 && on "Listy list" "To do" "On your desktop" "Notes" "One each" && up "$n" && sleep 0.5; }
for how in now later empty emptylater; do
    desk --demo-desk --demo-desk-view both --demo-printer -TryGone "$how"
    for _ in 1 2 3; do list; done; sleep 6
    a="$(many "Listy.HeldSheet>") $(many NSMenuImpl) $(memory)"
    for _ in 1 2 3 4 5; do list; done; sleep 6
    echo "KEPT $how: HeldSheet, menus, memory: $a then $(many "Listy.HeldSheet>") $(many NSMenuImpl) $(memory)"
    if [ "$how" = now ]; then
        sudo heap "$PID" --addresses='.*DeskHosting.*' 2>/dev/null | grep -E "0x" | tail -12 > "$WORK/hosts.txt"; cut -c1-160 "$WORK/hosts.txt"
        sudo heap "$PID" --addresses='_NSMenuImpl' 2>/dev/null | grep -E "0x" | tail -4 > "$WORK/menus2.txt"
        for a in $(grep -oE "0x[0-9a-f]+" "$WORK/hosts.txt" | sort -u | head -3) $(grep -oE "0x[0-9a-f]+" "$WORK/menus2.txt" | sort -u | head -2); do
            echo "TRACE $a"; sudo leaks "$PID" --traceTree="$a" 2>/dev/null | cut -c1-230 | grep -v "^$" | head -45
        done
    fi
done
desk --demo-desk --demo-desk-view both --demo-printer
for i in $(seq 1 40); do
    : > "$WORK/menus.txt"
    hand rightat $(middle "$s" "$base"); sleep 0.8; hand choose "On your desktop" "Rail" | tee "$WORK/c.txt"; sleep 0.6
    [ -s "$WORK/c.txt" ] && echo "PICK $i by keyboard"
    away "$n" 2>/dev/null || { echo "STAYED $i"; hand windows; sleep 10; [ -n "$(win "$n")" ] && echo "STAYS $i after 16 s"; shot "stays-$i"; }
    hand rightat $(middle "$s" "$base"); sleep 0.8; hand choose "On your desktop" "Both" > /dev/null; sleep 0.6; up "$n" 2>/dev/null || echo "NOT BACK $i"
done
echo "PICKS done"
