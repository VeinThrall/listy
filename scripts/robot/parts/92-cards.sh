# Cards that have to move while they're being laid out: opened low on the screen, and growing with every step you add. Nothing may
# be thrown inside macOS's layout by that: it goes on afterwards, but Listy is half done from then on, and can crash much later.
#   "cards debug=1": in the debugger, which says who did it.
cards_debug=""; case " $PARTS " in *" cards "*" debug=1 "*) cards_debug=1 ;; esac
# What macOS wrote down about it while this Listy ran.
thrown() {
    log show --last 3m --style compact --predicate "processID == $PID AND (category == 'DisplayCycle' OR category == 'HIExceptions' OR eventMessage CONTAINS 'NSGenericException' OR eventMessage CONTAINS 'Publishing changes' OR eventMessage CONTAINS 'layoutSubtreeIfNeeded')" 2>/dev/null \
        | tail -n +2 | sed -E 's/^[0-9-]+ [0-9:.]+ +//; s/Listy\[[0-9:a-f]+\]//; s/0x[0-9a-f]+/0x…/g' | cut -c1-240 | sort | uniq -c | sort -rn
}
for y in 1040 900; do
    for card in long quiz mine; do
        quit; hand --app Finder hoverat 300 "$y" 2>/dev/null
        if [ -n "$cards_debug" ]; then debugger; sleep 2; fi
        start --demo-page today --demo-card "$card"
        [ -z "$cards_debug" ] || sleep 25
        there "Add a step" 8; shot "card-$card-$y"
        for i in 1 2 3 4 5 6 7 8 9 10; do hand click "Add a step" && hand type "Part $i" && hand key return; sleep 0.25; done
        shot "card-$card-$y-more"
        hand key esc; sleep 0.5
        try 60 "$card at $y: Listy keeps running" alive
        thrown > "$WORK/thrown.txt"; why="$(head -1 "$WORK/thrown.txt" | cut -c1-160)"
        if grep -qE "Exception|Publishing|DisplayCycle" "$WORK/thrown.txt"; then bad 60 "$card at $y: nothing is thrown while it's laid out"; else why=""; good 60 "$card at $y: nothing is thrown while it's laid out"; fi
        why=""; echo "::group::what macOS said"; cat "$WORK/thrown.txt"; echo "::endgroup::"
        undebug
    done
done
