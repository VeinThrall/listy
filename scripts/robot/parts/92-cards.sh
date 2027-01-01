# Cards that have to move while they're being laid out: opened low on the screen, and growing with every step you add. Nothing may
# be thrown inside macOS's layout by that: it goes on afterwards, but Listy is half done from then on, and can crash much later.
# That's what happened with a ticket taller than its window: SwiftUI made the window bigger, and every picture of the motion that
# Listy moved it with made it smaller again. (Now and then too often for macOS. CardTests has forty of them.)
#   "cards debug=1": in the debugger, which says who did it.
cards_debug=""; part "debug=1" && cards_debug=1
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
        there "Add a step" $([ -n "$cards_debug" ] && echo 90 || echo 8); shot "card-$card-$y"
        for i in 1 2 3 4 5 6 7 8 9 10; do hand click "Add a step" && hand type "Part $i" && hand key return; sleep 0.25; done
        shot "card-$card-$y-more"
        # With a full note too it's taller than most, and its window has to grow.
        if [ "$card" = long ]; then
            hand click --in "~Listy: Finish" "~Ana has the numbers" && sleep 0.4
            for i in 1 2 3 4 5; do hand type " Ask her for last year's too, and print the charts on thick paper for the class."; sleep 0.3; done
            hand click "Add a step"; sleep 1; shot "card-$card-$y-full"
            # Opened again like that, from the quick bar, with the pointer between two pixels (which is where it mostly is).
            for at in "1697.5 324.5" "700.5 $y.5" "1200 500.5" "700.5 300"; do
                # shellcheck disable=SC2086
                hand key esc; sleep 0.6; hand hoverat $at; hand key ctrl+alt+space; sleep 1; hand type "group report"; sleep 0.8
                hand key down; sleep 0.3; hand key return; sleep 1.5; hand windows | grep "Listy: Finish" | sed "s/^/     pointer at $at, window /"
            done
            there "Add a step" 5; shot "card-$card-$y-again"
        fi
        hand key esc; sleep 0.5
        try 60 "$card at $y: Listy keeps running" alive
        thrown > "$WORK/thrown.txt"; why="$(head -1 "$WORK/thrown.txt" | cut -c1-160)"
        if grep -qE "Exception|Publishing|DisplayCycle" "$WORK/thrown.txt"; then bad 60 "$card at $y: nothing is thrown while it's laid out"; else why=""; good 60 "$card at $y: nothing is thrown while it's laid out"; fi
        why=""; echo "::group::what macOS said"; cat "$WORK/thrown.txt"; echo "::endgroup::"
        undebug
    done
done
