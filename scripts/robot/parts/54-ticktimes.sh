# A second ticket ticked while the first is still in the air, or just as it lands: again and again, a little later each time.
# Then with the button held down until after the first has landed: the rail mustn't be drawn anew under it.
. "$HERE/desk.sh"
r="Listy rail"
box() { hand find --in "$r" --by "~$1, due" --role button "Done" | awk '{ print int($1 + $3 / 2), int($2 + $4 / 2) }'; }
# pair LOOK SECONDS HELD
pair() {
    desk --demo-desk --demo-desk-view rail --demo-rail-look "$1" --demo-spike 0
    local one two; one="$(box "Group call for FDNMANP")"; two="$(box "Email Ms. Reyes")"
    hand clickat $one; sleep "$2"; hand clickat $two "$3"
    sleep 2.4
    echo "---- $1 $2"; tail -n +2 "$EVENTS" | grep -v "Email is at" | tail -40
    try L7 "$1, $2 s, held for $3 s: both are gone" is "$(hand count --in "$r" "Group call for FDNMANP")$(hand count --in "$r" "Email Ms. Reyes")" 00
}
for look in kitchen cafe; do
    for d in 0.35 0.40 0.45 0.50 0.55 0.60 0.40 0.45 0.50 0.55 0.60 0.40 0.45 0.50 0.55 0.60; do pair "$look" "$d" 0.06; done
done
