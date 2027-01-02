# The names of symbols: each comes up when the pointer gets there, goes when it leaves, and none stays behind.
. "$HERE/desk.sh"
# (They're the only windows without a name of their own that are this low.)
tags() { hand windows | awk 'NF == 5 && $5 < 60 && $1 > 20' | wc -l | tr -d ' '; }
# named WHAT ARGS…: points at it, and away again.
named() {
    local what="$1"; shift
    try N1 "$what: found" hand hover "$@"; sleep 0.7
    # (On a busy Mac it's a little later. One that hasn't come after three seconds doesn't come at all.)
    for late in $(seq 0 8); do [ "$(tags)" = 1 ] && break; sleep 0.3; done
    [ "$late" -eq 0 ] || echo "  ($what: its name was late, or didn't come: looked $((late + 1)) times)"
    try N1 "$what: its name comes up" is "$(tags)" 1
    [ "$what" = "New task" ] && shot names
    hand hoverat 960 1060; sleep 0.6
    try N1 "$what: and goes" is "$(tags)" 0
}
start --demo-page orders
hand hoverat 960 1060; sleep 1
named Today "~Today, " --role button
for p in Tasks Calendar "Exam Prep" Report Settings; do named "$p" "$p" --role button; done
named "New task" "New task" --role button
for t in Done "Start cooking" More; do named "a ticket's $t" --by "~Business Case Analysis, due" "$t"; done
# From one to the next, without a stop.
for p in Tasks Calendar "Exam Prep" Report Tasks; do hand hover "$p" --role button; done; sleep 0.7
try N1 "from one to the next: only the last one's is there" is "$(tags)" 1
hand click "Calendar" --role button; sleep 1.2
try N1 "a click puts it away" is "$(tags)" 0
hand hoverat 960 1060
desk --demo-desk --demo-desk-view rail --demo-spike 3
r="Listy rail"
hand hoverat 960 300; sleep 1
named "the rail's +" --in "$r" "New task" --role button
named "an end of the rail" --in "$r" "Right end of the rail"
named "a ticket's box on the desktop" --in "$r" --by "~Business Case Analysis, due" --role button "Done"
