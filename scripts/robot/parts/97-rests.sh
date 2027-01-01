# (For finding out only.) You rest on the spike's little flame for a moment before you click it. With a ticket behind it, which
# of the two gets the click?
. "$HERE/desk.sh"
rests() { # rests SECONDS TRY
    local s="$1" what="$2" before x y w h
    start --demo-page orders --demo-tasks-view rail --demo-year --demo-spike 5 --demo-size 1240x820 --demo-try "$what" || return 0
    sleep 1.2; hand hoverat 960 1070; sleep 0.3
    read -r x y w h <<< "$(hand find "Burn the done tickets now")"
    x=$((x + w / 2)); y=$((y + h / 2))
    hand hoverat "$x" "$y"; sleep "$s"; shot "rest-$s-$what"
    before="$(events "ticket writing")"
    hand clickat "$x" "$y"; sleep 1.2; shot "rest-$s-$what-clicked"
    try F3 "$s s, $what: not one on the ticket" is "$(events "ticket writing")" "$before"
    sleep 4.5
    try F3 "$s s, $what: and the spike burns" there "~0 of 7 done tickets" 2
}
for t in now loose together "together,loose"; do rests 1 "$t"; done
rests 0.3 now
rests 0 now
