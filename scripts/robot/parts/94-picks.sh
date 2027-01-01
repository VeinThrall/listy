# Picking in Settings: what you pick is picked at once, and SwiftUI doesn't complain. (When a setting changes while it's drawing,
# everything that listens to it changes in the middle of that too.)
#   "picks debug=1": in the debugger, which says who did it.
picks_debug=""; part "debug=1" && picks_debug=1
quit
if [ -n "$picks_debug" ]; then debugger; sleep 2; fi
start --demo-page today --demo-settings look --demo-desk
[ -z "$picks_debug" ] || sleep 25
there "From the right" 8; shot picks
# picks WHAT HAND-ARGUMENTS…: picks it, and looks whether it's picked and nobody complained.
picks() {
    local what="$1" from said; shift
    hand show --in Look "$@" >/dev/null 2>&1; from="$(date '+%Y-%m-%d %H:%M:%S')"; sleep 1
    hand click --in Look "$@"; sleep 1.5
    try 62 "$what: it's picked" grep -qE '(^|\| )1( \||$)' <<< "$(hand value --in Look "$@" 2>/dev/null)"
    said="$(complaints "$from")"; why="$(echo "$said" | head -1 | cut -c1-200)"
    if [ -n "$said" ]; then bad 62 "$what: no complaints"; else why=""; good 62 "$what: no complaints"; fi
    why=""
}
picks "the tape" --role radiobutton "From the right"
picks "the tape, back" --role radiobutton "With the paper"
picks "how many notes" --role radiobutton "12"
picks "all notes" --role radiobutton "All"
try 62 "Listy keeps running" alive
undebug
