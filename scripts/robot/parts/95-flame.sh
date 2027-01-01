# (For finding out only.) A real click on the little flame: with each of two changes left out, with and without a ticket behind it.
. "$HERE/desk.sh"
flame() { # flame WHAT args…
    local what="$1" before; shift
    start --demo-page orders --demo-tasks-view rail --demo-spike 5 "$@" || return 0
    sleep 1.2; hand hoverat 960 1070; sleep 0.3
    before="$(events "ticket writing")"
    hand click "Burn the done tickets now"; sleep 1.2; shot "flame-$what"
    try F1 "$what: not one on the ticket" is "$(events "ticket writing")" "$before"
    sleep 4.5
    try F1 "$what: and the spike burns" there "~0 of 7 done tickets" 2
}
[ -n "${FLAME_TRIES:-}" ] || FLAME_TRIES="nothing noexclude flameview,noexclude flameshape,noexclude flameview"
for t in $FLAME_TRIES; do flame "few-$t" --demo-try "$t"; flame "year-$t" --demo-year --demo-size 1240x820 --demo-try "$t"; done
