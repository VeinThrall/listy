# (For finding out only.) What's behind the spike or the jar can be used: the page scrolls with the pointer on it, and the
# pan and the menu of a ticket that hangs there work.
. "$HERE/desk.sh"
# nearest NAME X Y: the middle of the one that's nearest to that.
nearest() { hand names "$1" | python3 -c '
import re, sys
x, y = map(float, sys.argv[1:3]); best = None
for l in sys.stdin:
    m = re.search(r"(-?\d+),(-?\d+) (\d+)x(\d+)", l)
    if not m: continue
    a, b, w, h = map(float, m.groups()); c = (a + w / 2, b + h / 2)
    d = abs(c[0] - x) * 4 + abs(c[1] - y)
    if best is None or d < best[0]: best = (d, int(c[0]), int(c[1]))
if best: print(best[1], best[2])
' "$2" "$3"; }
close() { [ "$(( $1 > $2 ? $1 - $2 : $2 - $1 ))" -le "$3" ] || { echo "$1 is too far from $2" >&2; return 1; }; }
for look in kitchen cafe evening; do
    start --demo-page orders --demo-tasks-view rail --demo-year --demo-spike 5 --demo-rail-look "$look" --demo-size 1240x820 || continue
    sleep 1.2; hand hoverat 960 1070; sleep 0.3
    read -r x y w h <<< "$(hand find "~of 7 done tickets")"
    px=$((x + w / 2 + 14)); py=$((y + h - 96))
    read -r ax ay <<< "$(nearest "Start cooking" "$px" "$py")"
    hand wheelat "$px" "$py" 150; sleep 0.6
    # (The same one, 150 higher.)
    read -r bx by <<< "$(nearest "Start cooking" "$ax" "$((ay - 150))")"
    try T1 "$look: the page scrolls with the pointer on it ($ay to $by)" close "$by" "$((ay - 150))" 14
    for _ in 1 2 3; do
        read -r bx by <<< "$(nearest "Start cooking" "$px" "$py")"
        [ "$by" -ge "$((py - 8))" ] && [ "$by" -le "$((py + 8))" ] && break
        hand wheelat "$px" "$py" "$((by - py))"; sleep 0.5
    done
    echo "$look: the spot is $px,$py, the pan is at $bx,$by"
    hand hoverat 960 1070; sleep 0.5; shot "through-$look"
    hand hoverat "$bx" "$by"; sleep 0.8; shot "through-$look-aside"
    try T2 "$look: nothing is cooking yet" gone "Stop cooking" 1
    hand clickat "$bx" "$by"; sleep 0.8
    try T2 "$look: the pan behind it works" there "Stop cooking" 3
    read -r mx my <<< "$(nearest "More" "$((bx + 36))" "$by")"
    hand hoverat "$mx" "$my"; sleep 0.6; hand clickat "$mx" "$my"; sleep 0.9; shot "through-$look-menu"
    try T3 "$look: and so does its menu" hand choose "Details"
    sleep 1; shot "through-$look-details"
    hand key esc; sleep 0.6
done
