# (For finding out only.) The same clicks as in the kitchen of 35-behind.sh, ten times over: how often does the ticket get the
# click that was meant for the little flame?
. "$HERE/desk.sh"
look() { screencapture -x -t jpg "$TMPDIR/often.jpg"; }
for n in 1 2 3 4 5 6 7 8 9 10; do
    start --demo-page orders --demo-tasks-view rail --demo-year --demo-spike 5 --demo-rail-look kitchen --demo-size 1240x820 || continue
    sleep 1.2; hand hoverat 960 1070; sleep 0.3
    read -r x y w h <<< "$(hand find "~of 7 done tickets")"
    px=$((x + w / 2 - 34)); py=$((y + h - 78))
    look; before="$(events "ticket writing")"
    hand hoverat "$px" "$py"; sleep 0.8; look
    hand clickat "$px" "$py"; sleep 0.8
    wrote="$(events "ticket writing")"; look
    hand key esc; gone "~Keep it, or just click away" 3; look
    hand hoverat 960 1070; sleep 0.6
    hand click "Burn the done tickets now"; sleep 1.6
    [ "$n" -gt 2 ] || shot "often-$n"
    try F4 "$n: written on ($before to $wrote), then the flame got its click" is "$(events "ticket writing")" "$wrote"
done
