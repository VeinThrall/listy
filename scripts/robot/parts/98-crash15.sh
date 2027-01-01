# (For finding out only.) A done ticket in a room on this macOS: does Listy stop, and why?
./scripts/usual-mac.sh
sw_vers; uname -m
held() { hand value "~ of 7 done tickets" 2>/dev/null | grep -oE '[0-9]+ of 7' | head -1 | cut -d' ' -f1; }
why_stopped() { for _ in $(seq 1 25); do ls "$HOME"/Library/Logs/DiagnosticReports/Listy* > /dev/null 2>&1 && break; sleep 1; done; sleep 2; python3 scripts/crashdump.py; rm -f "$HOME"/Library/Logs/DiagnosticReports/Listy*; }
for look in cafe evening pastry tiles kitchen; do
    stops=0; rounds=0
    for round in 1 2 3; do
        rounds=$((rounds + 1))
        start --demo-page orders --demo-tasks-view rail --demo-rail-look $look --demo-spike 2 || { echo "didn't start"; why_stopped; continue; }
        for t in "Business Case Analysis" "Data Privacy Notice form" "Quiz 4: Ratio Analysis" "Reflection Journal: Week 10"; do
            hand press --by "~$t" --role button "Done" 2>/dev/null; sleep 2.2
            alive 2>/dev/null || break
            echo "$look $round: $t done, $(held) of 7"
            [ "$t" = "Business Case Analysis" ] && { hand press "Undo"; sleep 1.2; hand key cmd+1; sleep 1; hand key cmd+2; sleep 1.4; }
        done
        alive 2>/dev/null || { stops=$((stops + 1)); echo "STOPPED: $look, round $round, at $t"; why_stopped; }
    done
    echo "RESULT $look: stopped $stops of $rounds times"
done
try X1 "done" true
