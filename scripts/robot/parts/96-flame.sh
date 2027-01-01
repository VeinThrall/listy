# (For finding out only.) The little flame of the spike, after the ticket behind it was pointed at, or written on.
. "$HERE/desk.sh"
after() { # after HISTORY TRY
    local history="$1" try="$2" before x y w h px py
    start --demo-page orders --demo-tasks-view rail --demo-year --demo-spike 5 --demo-size 1240x820 --demo-try "$try" || return 0
    sleep 1.2; hand hoverat 960 1070; sleep 0.3
    read -r x y w h <<< "$(hand find "~of 7 done tickets")"
    px=$((x + w / 2 - 34)); py=$((y + h - 78))
    if [ "$history" != "nothing" ]; then hand hoverat "$px" "$py"; sleep 0.8; fi
    if [ "$history" = "written" ]; then hand clickat "$px" "$py"; sleep 0.8; hand key esc; sleep 1; fi
    hand hoverat 960 1070; sleep 0.6
    before="$(events "ticket writing")"
    hand click "Burn the done tickets now"; sleep 1.2; shot "flame-$history-$try"
    try F2 "$history, $try: not one on the ticket" is "$(events "ticket writing")" "$before"
    sleep 4.5
    try F2 "$history, $try: and the spike burns" there "~0 of 7 done tickets" 2
}
for t in noexclude "noexclude,loose" "noexclude,together" flame; do after written "$t"; done
after seen noexclude
after nothing noexclude
