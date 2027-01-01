# The menu beside the numbers on Today, opened a moment after Undo brought a task back. Each time it says whether the menu came up
# and who got the click.
#   Not part of "all". times=N: how many rounds (3).
case " $PARTS " in *" undomenu "*) ;; *) return 0 ;; esac
times="$(sed -nE 's/.* times=([0-9]+) .*/\1/p' <<< " $PARTS ")"
RANGE="~Change how far ahead this counts"
start --demo-page today; sleep 2
# idle=N: without the Undo, that often from each place the pointer can come from: a control that says its name, words, nothing, and
# where the menu's own item was. When the menu isn't open a moment later: which windows there were, and what macOS wrote down.
idle="$(sed -nE 's/.* idle=([0-9]+) .*/\1/p' <<< " $PARTS ")"
if [ -n "$idle" ]; then
    stays() {
        local from="$1" ear at
        case "$from" in name) hand hover --role button "~ done" ;; words) hand hover "New task" --role textfield ;; nothing) hand hoverat 1000 1000 ;;
            item) hand press "$RANGE" --role menubutton; sleep 1; hand choose "This week" ;; esac
        sleep 2
        hand heard 3 > "$WORK/heard.txt" 2>&1 & ear=$!
        sleep 0.5; hand windows; at="$(date '+%Y-%m-%d %H:%M:%S')"
        hand press "$RANGE" --role menubutton
        for _ in 1 2 3 4 5 6; do echo "$(date +%T) $(hand windows | awk '$4 != 1220' | tr '\n' '|')"; sleep 0.1; done
        hand windows | grep -q '^101 ' && { hand key esc; wait "$ear" 2>/dev/null; return 0; }
        wait "$ear" 2>/dev/null; cat "$WORK/heard.txt"
        log show --start "$at" --info --debug --style compact --predicate "process == 'Listy'" 2>/dev/null | cut -c1-230 | head -150 > "$WORK/log.txt"
        echo "the menu isn't open any more" >&2; return 1
    }
    for i in $(seq 1 "$idle"); do for from in name words nothing item; do
        rm -f "$WORK/log.txt"; try 19 "$i: the menu stays open, the pointer coming from $from" stays "$from"
        [ -s "$WORK/log.txt" ] && { echo "::group::what macOS wrote down"; cat "$WORK/log.txt"; echo "::endgroup::"; }
        sleep 2
    done; done
    quit
    return 0
fi
# after SECONDS: ticks the first task, takes it back, and picks in the menu that long afterwards. "never": without the tick.
after() {
    local wait="$1" ear came=""
    if [ "$wait" != never ]; then
        hand press --by "~Reflection Journal: Week 10" --role button "Done" || return 1
        hand wait "Undo" 6 && sleep 1.5
        hand press "Undo" && hand wait "~Reflection Journal: Week 10" 6 --role button || return 1
        sleep "$wait"
    fi
    hand heard 4 > "$WORK/heard.txt" 2>&1 & ear=$!
    hand press "$RANGE" --role menubutton
    for _ in 1 2 3 4; do came="$came $(hand windows | grep -vc '^[0-9-]* [0-9-]* [0-9-]* 1220 ')"; sleep 0.2; done
    echo "windows besides Listy's:$came"; hand windows
    hand choose "These 2 weeks"
    wait "$ear" 2>/dev/null; cat "$WORK/heard.txt"
    hand wait "~These 2 weeks" 3 --role menubutton
}
for i in $(seq 1 "${times:-3}"); do
    for wait in never 0 0.4 1 2 4; do
        try 19 "round $i: the menu, $wait s after Undo" after "$wait"
        hand key esc; sleep 0.5
        hand press "$RANGE" --role menubutton; sleep 1; hand choose "This week" > /dev/null; sleep 7
    done
done
