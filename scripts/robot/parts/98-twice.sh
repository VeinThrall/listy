# (For finding out only.) Two clicks at the same place, as people do: a station's arrows, its trash, and the spike's flame.
. "$HERE/real.sh"
order() { setting stations | python3 -c 'import json, sys; v = json.load(sys.stdin); print(" ".join(s["name"].replace(" ", "_") for s in v) if v else "as they were")'; }
twice() { # twice X Y PAUSE TIMES
    for _ in $(seq 1 "$4"); do hand clickat "$1" "$2"; sleep "$3"; done
}
# row NAME BUTTON: the middle of that button beside the station.
row() { hand find "$2" --role button --by "$1" | awk '{print int($1 + $3 / 2), int($2 + $4 / 2)}'; }
fresh
settings_page Stations
shot twice-before
read -r x y <<< "$(row Deadline "Move up")"; echo "Deadline's arrow is at $x,$y"
twice "$x" "$y" 0.5 3
sleep 0.6; echo "three clicks on Deadline's upper arrow: $(order)"; shot twice-up
hand press "Restore the default stations"; sleep 0.8; hand press --role button "Restore defaults"; sleep 0.8
read -r x y <<< "$(row Exam "Move down")"
twice "$x" "$y" 0.5 3
sleep 0.6; echo "three clicks on Exam's lower arrow: $(order)"
hand press "Restore the default stations"; sleep 0.8; hand press --role button "Restore defaults"; sleep 0.8
read -r x y <<< "$(row Quiz "Delete")"; echo "Quiz's trash is at $x,$y"
hand double "Delete" --role button --by "Quiz"; sleep 1
echo "a double click on Quiz's trash: $(order)"; shot twice-trash
hand press "Undo"; sleep 0.8; echo "and Undo: $(order)"
hand press "Restore the default stations"; sleep 0.8; hand press --role button "Restore defaults"; sleep 0.8
twice "$x" "$y" 0.35 2; sleep 0.6
echo "two clicks on it, a third of a second apart: $(order)"
try T9 "Listy keeps running" alive
