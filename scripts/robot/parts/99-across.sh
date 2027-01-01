# (For finding out only.) You come to the spike's little flame over its papers, as people do, so it's see-through by then.
. "$HERE/desk.sh"
across() { # across SECONDS TRY
    local s="$1" what="$2" before x y w h px py
    start --demo-page orders --demo-tasks-view rail --demo-year --demo-spike 5 --demo-size 1240x820 --demo-try "$what" || return 0
    sleep 1.2; hand hoverat 960 1070; sleep 0.3
    read -r x y w h <<< "$(hand find "Burn the done tickets now")"
    x=$((x + w / 2)); y=$((y + h / 2)); px=$((x - 60)); py=$((y - 50))
    hand hoverat "$px" "$py"; sleep 0.8
    hand hoverat "$x" "$y"; sleep "$s"; shot "across-$s-$what"
    before="$(events "ticket writing")"
    hand clickat "$x" "$y"; sleep 1.2; shot "across-$s-$what-clicked"
    try F5 "$s s, $what: not one on the ticket" is "$(events "ticket writing")" "$before"
    sleep 4.5
    try F5 "$s s, $what: and the spike burns" there "~0 of 7 done tickets" 2
}
across 1 now; across 0.3 now; across 0 now
across 1 loose; across 1 together; across 1 "together,loose"
