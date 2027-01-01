# The same tasks are in the window, on the desktop, on the tab, in the menu bar and on the quick bar. They're ticked anywhere, one
# right after the other, also the same one in two places. After that all of them say the same.
. "$HERE/desk.sh"
s="Listy spike"; base="Drag the base to move the spike"; f="What did you do?"
notes() { hand windows | grep -oE "Listy note: .*"; }
done_anywhere() { local n; n="$(hand count --role button "Done")"; [ "$n" -gt 0 ] && hand press --role button --nth $((RANDOM % n + 1)) "Done"; }
twice() { # One task in two places.
    local t="$1" n; n="$(hand count --role button --by "~$t" "Done")"; [ "$n" -gt 1 ] || return 0
    hand press --role button --by "~$t" "Done"; hand press --role button --by "~$t" --nth 2 "Done"; }
titles=("Reflection Journal: Week 10" "Business Case Analysis" "Quiz 4: Ratio Analysis" "Data Privacy Notice form" "Group case presentation" "Midterm Exam" "Email Ms. Reyes" "Buy index cards" "Group call for FDNMANP" "Print NSTP waiver")
i=0
for how in "rail each both" "notes list notes" "notes each rail" "both list both"; do
    read -r page style view <<< "$how"; i=$((i + 1)); RANDOM=$((i * 101))
    start --demo-page orders --demo-tasks-view "$page" --demo-notes-style "$style" --demo-desk --demo-desk-view "$view" --demo-desk-count 0 --demo-printer --demo-spike 1
    [ "$i" -eq 1 ] && hand tree | grep "Window/"
    for round in 1 2 3; do
        for _ in $(seq 1 7); do
            case $((RANDOM % 9)) in
            0|1|2|3) done_anywhere ;;
            4) twice "${titles[$((RANDOM % 10))]}" ;;
            5) hand status; sleep 0.5; done_anywhere; hand key esc ;;
            6) hand key ctrl+alt+space; sleep 0.5; done_anywhere; hand key esc ;;
            7) hand press --in "Listy: Undo" --role button "~Undo" ;;
            8) hand press "Undo" ;;
            esac 2> /dev/null
        done
        sleep 9
        try U9 "$how, $round: Listy keeps running" alive || break
        shot "everywhere-$i-$round"
        # What the receipt says is done, and what isn't on the desktop any more.
        hand tree > "$WORK/all.txt"
        for t in "${titles[@]}"; do
            low="$(echo "$t" | tr '[:upper:]' '[:lower:]')"
            paid=0; grep -i "${low}, DONE" "$WORK/all.txt" > /dev/null && paid=1
            open=0; grep -F "Button" "$WORK/all.txt" > /dev/null; [ "$(hand count --in "~Listy note: $t" "$t" 2>/dev/null)" != 0 ] && open=1
            for w in "Listy rail" "Listy list"; do [ "$(hand count --in "$w" "$t" 2>/dev/null)" != 0 ] && open=1; done
            echo "$t: done on the receipt $paid, on the desktop $open"
        done > "$WORK/says.txt"
        cat "$WORK/says.txt"
        try U9 "$how, $round: no task is both done and there" is "$(grep "receipt 1, on the desktop 1" "$WORK/says.txt")" ""
        [ "$style" = list ] || try U9 "$how, $round: and none is neither" is "$(grep "receipt 0, on the desktop 0" "$WORK/says.txt")" ""
    done
done
