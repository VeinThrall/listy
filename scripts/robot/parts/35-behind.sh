# A ticket behind the spike, the jar, the box or the card: point at it and they stand aside, and a click there reaches the
# ticket. (They're in a view of their own, which mustn't take a click away from what's behind.)
. "$HERE/desk.sh"
sizes="1240x820 1240x790 1240x760 1420x820 1420x780 1240x850 1420x850"
# hangs X Y TOP BOTTOM: the ticket that's there, and at least so far from its upper and its lower edge.
hangs() {
    hand names "~" | grep -E ", (due|missed) " | python3 -c '
import re, sys
x, y, top, bottom = map(float, sys.argv[1:5])
for l in sys.stdin:
    m = re.search(r"(-?\d+),(-?\d+) (\d+)x(\d+)", l)
    if not m: continue
    a, b, w, h = map(float, m.groups())
    if 120 < w < 260 and a + 8 < x < a + w - 8 and b + top < y < b + h - bottom: print(l.strip()); break
' "$@"
}
# behind LOOK: starts with a window in which a ticket hangs behind it, and says where on the screen that is.
behind() {
    local size x y w h
    ticket=""
    for size in $sizes; do
        start --demo-page orders --demo-tasks-view rail --demo-year --demo-spike 5 --demo-rail-look "$1" --demo-size "$size" || continue
        sleep 1.2; hand hoverat 960 1070; sleep 0.3
        read -r x y w h <<< "$(hand find "~of 7 done tickets")"
        [ -n "${h:-}" ] || continue
        # (On the lowest paper, a little beside the middle: clear of the rod, the number under it and the button.)
        px=$((x + w / 2 - 34)); py=$((y + h - 78))
        ticket="$(hangs "$px" "$py" 60 50)"
        [ -n "$ticket" ] && { echo "$1, ${size}: $px,$py is on $ticket"; return 0; }
    done
}
for look in kitchen cafe pastry evening; do
    behind "$look"; try B1 "$look: a ticket hangs behind it (${ticket:0:60})" test -n "$ticket"
    [ -n "$ticket" ] || continue
    shot "behind-$look"
    before="$(events "ticket writing")"
    hand hoverat "$px" "$py"; sleep 0.8; shot "behind-$look-aside"
    hand clickat "$px" "$py"; sleep 0.8
    try B1 "$look: a click there writes on that ticket" is "$(events "ticket writing")" "$((before + 1))"
    shot "behind-$look-writing"
    hand key esc
    try B1 "$look: esc puts the pen down" gone "~Keep it, or just click away" 3
    shot "behind-$look-esc"
    hand hoverat 960 1070; sleep 0.6
    # Its own button still works.
    case "$look" in
        kitchen) now="Burn the done tickets now" ;;
        cafe) now="Make the coffee now" ;;
        pastry) now="Tie up the box now" ;;
        *) now="Hand in the card now" ;;
    esac
    try B2 "$look: “${now}”" hand click "$now"
    sleep 1.6; shot "behind-$look-now"; sleep 4.5
    try B2 "$look: and it's empty" there "~0 of 7 done tickets"
    shot "behind-$look-empty"
done
# The little flame at the foot of the spike lights it, also with a ticket right behind it, and when you come to it over the
# papers: they're see-through by then.
ticket=""
for size in $sizes; do
    start --demo-page orders --demo-tasks-view rail --demo-year --demo-spike 5 --demo-size "$size" || continue
    sleep 1.2; hand hoverat 960 1070; sleep 0.3
    read -r x y w h <<< "$(hand find "Burn the done tickets now")"
    [ -n "${h:-}" ] || continue
    ticket="$(hangs "$((x + w / 2))" "$((y + h / 2))" 10 10)"
    [ -n "$ticket" ] && break
done
try B3 "a ticket hangs behind the flame (${ticket:0:60})" test -n "$ticket"
if [ -n "$ticket" ]; then
    before="$(events "ticket writing")"
    hand hoverat "$((x + w / 2 - 60))" "$((y + h / 2 - 50))"; sleep 0.8
    hand click "Burn the done tickets now"; sleep 1.2; shot behind-flame
    try B3 "a click on the flame isn't one on the ticket" is "$(events "ticket writing")" "$before"
    sleep 4.5
    try B3 "and the spike burns" there "~0 of 7 done tickets"
fi
