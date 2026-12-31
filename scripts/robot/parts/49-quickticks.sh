# Two tickets ticked quickly on the desktop's rail, in every look and with 0.1 to 0.6 seconds in between: the right two go.
. "$HERE/desk.sh"
r="Listy rail"
box() { hand find --in "$r" --by "~$1, due" --role button "Done" | awk '{ print int($1 + $3 / 2), int($2 + $4 / 2) }'; }
# pair SECONDS ONE TWO HOW-MANY: ticks both, and looks what's gone and how many are on the spike then.
pair() {
    local wait="$1" one two; one="$(box "$2")"; two="$(box "$3")"
    try L6 "$look, $wait s: $2, then $3" test -n "$one" -a -n "$two"
    hand clickat $one; sleep "$wait"; hand clickat $two
    sleep 3.4
    try L6 "$look, $wait s: only those two are gone" is "$(hand count --in "$r" "$2")$(hand count --in "$r" "$3")" 00
    [ "$4" -eq 7 ] || try L6 "$look, $wait s: $4 on the spike" there "~$4 of 7 done tickets" 2
}
n=0; waits=(0.2 0.3 0.4 0.6 0.1 0.25 0.5)
next() { d="${waits[$((n % 7))]}"; n=$((n + 1)); }
for look in kitchen board whites cafe tiles pastry evening; do
    desk --demo-desk --demo-desk-view rail --demo-rail-look "$look" --demo-spike 0
    next; pair "$d" "Business Case Analysis" "Quiz 4: Ratio Analysis" 3
    next; pair "$d" "Group call for FDNMANP" "Email Ms. Reyes" 5
    next; pair "$d" "Reflection Journal: Week 10" "Data Privacy Notice form" 7
    try L6 "$look: and the seven burn" event "spike burned"
done
