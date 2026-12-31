# Trial: whether the rail lets clicks through for a moment while a ticket lands.
. "$HERE/desk.sh"
r="Listy rail"
box() { hand find --in "$r" --by "~$1, due" --role button "Done" | awk '{ print int($1 + $3 / 2), int($2 + $4 / 2) }'; }
for look in kitchen cafe; do
for n in 1 2 3; do
    desk --demo-desk --demo-desk-view rail --demo-rail-look "$look" --demo-spike 0
    one="$(box "Group call for FDNMANP")"; two="$(box "Email Ms. Reyes")"; three="$(box "Business Case Analysis")"
    read -r x y <<< "$two"
    hand under 5 $two $((x + 100)) $((y - 80)) $three 800 $((y - 158)) > "$WORK/under.txt" &
    sleep 0.6; [ $n = 1 ] && hand hoverat $two; [ $n = 3 ] && hand hoverat 300 300
    [ $n = 3 ] && hand press --in "$r" --by "~Group call for FDNMANP, due" --role button "Done" || hand clickat $one
    [ $n = 2 ] && hand hoverat $two
    wait
    echo "---- $look $n  (the box is at $two)"; sort -n "$WORK/under.txt" <(grep -E "^[0-9]+\.[0-9]+" "$EVENTS" | grep -v "Email is at") | tail -60
done
done
try L9 "looked" true
