# A second screen that's unplugged and comes back, and a smaller screen: no paper is lost.
. "$HERE/desk.sh"
clang -fobjc-arc -framework AppKit "$HERE/screens.m" -o "$WORK/screens" 2>&1 | grep -i error
SCREEN=""
# plug ARGS…: a screen comes. unplug: and goes.
plug() { "$WORK/screens" "$@" > "$WORK/screens.txt" 2>&1 & SCREEN=$!; sleep 4; cat "$WORK/screens.txt"; kill -0 $SCREEN 2>/dev/null; }
unplug() { [ -n "$SCREEN" ] && kill $SCREEN 2>/dev/null; wait $SCREEN 2>/dev/null; SCREEN=""; sleep 3; "$WORK/screens" list; }
# inside "x y w …" WIDTH: it's whole on a screen that wide. (Its window is a little bigger than the paper.)
inside() { local a; read -r -a a <<< "$1"; [ "${#a[@]}" -ge 3 ] && [ "${a[0]}" -ge -110 ] && [ $((a[0] + a[2])) -le $(($2 + 110)) ] || { echo "it's at “${1}”" >&2; return 1; }; }
n="Listy note: Buy index cards"; all=("$n" "Listy rail" "Listy spike" "Listy receipt printer")
where() { for w in "${all[@]}"; do echo "$w: $(win "$w")"; done; }

if plug second 1920 1080; then
    desk --demo-desk --demo-desk-view both --demo-printer
    sleep 1
    hand drag --in "$n" "Buy index cards" 1250 300 1.2; sleep 0.8
    hand drag "Drag to move the rail" 1950 -100 1.2; sleep 0.8
    hand drag "Drag the base to move the spike" 1700 -150 1.2; sleep 0.8
    read -r -a w <<< "$(win "Listy receipt printer")"
    hand dragat $((w[0] + 60)) $((w[1] + 40)) $((w[0] + 2060)) $((w[1] + 60)) 1.2; sleep 0.8
    where; places=(); for w in "${all[@]}"; do places+=("$(win "$w")"); done
    unplug; sleep 1; where; shot screens-unplugged
    for w in "${all[@]}"; do try 90 "the screen is gone, and “${w}” is on this one" inside "$(win "$w")" 1920; done
    # Used while it waits here: another rail, and a note that's done and brought back.
    hand click "Number of rails"; sleep 1
    try 90 "a note is done meanwhile" hand click --in "$n" "Done"; event "desk note burned"; hand press --in "Listy: Undo" --role button "~Undo"; sleep 1.5
    try 90 "the note is back after Undo" up "$n"
    plug second 1920 1080; sleep 2; where; shot screens-back
    for i in 0 2 3; do try 90 "the screen is back, and so is “${all[$i]}”" near "${places[$i]}" "$(win "${all[$i]}")" 4; done
    try 90 "and the rail" inside "$(read -r a b c d <<< "$(win "Listy rail")"; echo "$((a - 1920)) $b $c")" 1920
    unplug
else
    say "  (no second screen on this Mac)"
fi

desk --demo-desk --demo-desk-view both --demo-printer
where; "$WORK/screens" list
if plug small 1300; then
    wide="$(awk '/main/{print $3}' "$WORK/screens.txt")"
    where; shot screens-small
    for w in "${all[@]}"; do try 90 "on a screen of ${wide}, “${w}” is on it" inside "$(win "$w")" "$wide"; done
    unplug; sleep 1; where
else
    say "  (no smaller size on this Mac)"
fi
