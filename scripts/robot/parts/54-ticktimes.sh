# A second ticket ticked while the first is still in the air, or just as it lands: again and again, a little later each time.
. "$HERE/desk.sh"
r="Listy rail"
box() { hand find --in "$r" --by "~$1, due" --role button "Done" | awk '{ print int($1 + $3 / 2), int($2 + $4 / 2) }'; }
for look in kitchen cafe; do
    for d in 0.45 0.50 0.55 0.60 0.65 0.70 0.75 0.80 0.85 0.90 0.95 1.00; do
        desk --demo-desk --demo-desk-view rail --demo-rail-look "$look" --demo-spike 0
        one="$(box "Group call for FDNMANP")"; two="$(box "Email Ms. Reyes")"
        hand clickat $one; sleep "$d"; hand clickat $two
        sleep 0.15; [ "$d" = 0.60 ] && shot "ticktimes-$look"
        sleep 2.4
        try L7 "$look, $d s: both are gone" is "$(hand count --in "$r" "Group call for FDNMANP")$(hand count --in "$r" "Email Ms. Reyes")" 00
    done
done
