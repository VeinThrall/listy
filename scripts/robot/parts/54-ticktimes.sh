# A second ticket ticked while the first is still in the air, or just as it lands: again and again, a little later each time.
. "$HERE/desk.sh"
r="Listy rail"
box() { hand find --in "$r" --by "~$1, due" --role button "Done" | awk '{ print int($1 + $3 / 2), int($2 + $4 / 2) }'; }
# pair LOOK SECONDS ONE TWO
pair() {
    desk --demo-desk --demo-desk-view rail --demo-rail-look "$1" --demo-spike 0
    local one two; one="$(box "$3")"; two="$(box "$4")"
    hand clickat $one; sleep "$2"; hand clickat $two
    sleep 2.4
    try L7 "$1, $2 s: $3 and $4 are gone" is "$(hand count --in "$r" "$3")$(hand count --in "$r" "$4")" 00
}
for look in kitchen cafe; do
    for d in 0.35 0.40 0.45 0.50 0.55 0.60 0.65 0.70; do
        pair "$look" "$d" "Group call for FDNMANP" "Email Ms. Reyes"
        # (The second box is lower than the first.)
        pair "$look" "$d" "Business Case Analysis" "Quiz 4: Ratio Analysis"
    done
done
# With two rails the lowest boxes are at the bottom of the screen: the Undo slip isn't over the next one.
desk --demo-desk --demo-desk-view rail --demo-rails 2 --demo-spike 0
one="$(box "Data Privacy Notice form")"; two="$(box "Group case presentation")"
hand clickat $one; sleep 1.6; shot ticktimes-low
read -r -a slip <<< "$(win "Listy: Undo")"
try L8 "the Undo slip comes up (${slip[*]:-})" test "${#slip[@]}" -eq 4
y="${one#* }"; [ "${#slip[@]}" -eq 4 ] && try L8 "clear of the boxes (they're at $y)" test "$((slip[1] + slip[3]))" -lt "$y" -o "${slip[1]}" -gt "$y"
# (By now the rail may have closed up, and while it does a click doesn't count: Ticking.swift. So its box is looked for
# again, and clicked until the ticket is on its way.)
was="$(events "desk ticket spiked")"
for _ in 1 2 3; do
    two="$(box "Group case presentation")"; [ -n "$two" ] || break
    # shellcheck disable=SC2086
    hand clickat $two
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do [ "$(events "desk ticket spiked")" -gt "$was" ] && break 2; sleep 0.25; done
done
sleep 2.4
try L8 "and the next one is ticked" is "$(hand count --in "$r" "Data Privacy Notice form")$(hand count --in "$r" "Group case presentation")" 00
