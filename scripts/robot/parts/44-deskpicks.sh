# What you pick in a right-click menu on the desktop is picked, every time: right after something else changed, and after it was open for
# over a minute. (What SwiftUI draws anew while it is open closed the menu inside it: the printer's clock did that each minute.)
. "$HERE/desk.sh"
times="$(sed -nE 's/.* times=([0-9]+) .*/\1/p' <<< " $PARTS ")"
# rail=N: only the rail's own menu, open for over a minute, that often, and with the debugger: what closes it.
rail="$(sed -nE 's/.* rail=([0-9]+) .*/\1/p' <<< " $PARTS ")"
# views=N: the same with the spike's menu, picked at once.
views="$(sed -nE 's/.* views=([0-9]+) .*/\1/p' <<< " $PARTS ")"
desk --demo-desk --demo-desk-view notes --demo-desk-count 4 --demo-printer
n="Listy note: Buy index cards"; hold=""
up "$n"
# picked WHAT TO-CHECK… -- X Y ITEM…: picks it, and looks whether it came. When it didn't: where the click went, and what's checked in the menu.
picked() {
    local what="$1" check=(); shift
    while [ "$1" != -- ]; do check+=("$1"); shift; done; shift
    local x="$1" y="$2"; shift 2
    hand heard 90 > "$WORK/heard.txt" 2>&1 & local ear=$!
    rm -f "$WORK/menus.txt"; local from; from="$(date +%T)"
    hand rightat "$x" "$y"; sleep 0.8
    # How many menus are open, each time that changes.
    local eye=""; if [ -n "$hold" ]; then (was=""; while :; do now="$(hand windows | grep -c '^101 ')"; [ "$now" = "$was" ] || echo "$(date +%T) $now open"; was="$now"; sleep 0.4; done) > "$WORK/open.txt" 2>/dev/null & eye=$!; fi
    hand ${hold:+--pause "$hold"} choose "$@" > "$WORK/menus.txt" 2>&1 || hand key esc esc
    local clicked; clicked="$(date +%T)"
    sleep 0.6
    [ -z "$eye" ] || { kill "$eye" 2>/dev/null; wait "$eye" 2>/dev/null; }
    if "${check[@]}" 2>/dev/null; then good 78 "$what"; else
        bad 78 "$what"
        echo "##[group]opened at $from, clicked by $clicked"; cat "$WORK/menus.txt"; echo "--"; [ -z "$eye" ] || { cat "$WORK/open.txt"; echo "--"; }; cat "$WORK/heard.txt"; echo "--"; hand windows; echo "--"; tail -15 "$EVENTS"; echo "##[endgroup]"
        hand rightat "$x" "$y"; sleep 0.8; shot "after-$failed" 1100; hand key esc esc; sleep 0.5
        # Once more right away, only to tell whether the menu works at all: what was counted stays counted.
        hand rightat "$x" "$y"; sleep 0.8; hand choose "$@"; sleep 0.6
        "${check[@]}" 2>/dev/null && say "  (a quick second time it works)" || say "  (not a quick second time either)"
    fi
    kill "$ear" 2>/dev/null; wait "$ear" 2>/dev/null
}
if [ -n "$rail$views" ]; then
    r="Listy rail"
    picked "both, from the printer" up "$r" -- 130 90 "On your desktop" "Both"
    debugger "$PID" 'breakpoint set -r "cancelTracking" -s AppKit -G true -C "bt 60"' 'breakpoint set -n CancelMenuTracking -G true -C "bt 60"'; sleep 15
    for i in $(seq 1 "${views:-0}"); do
        # shellcheck disable=SC2046
        picked "$i: the rail, from the spike" away "$n" -- $(middle "Listy spike" "Drag the base to move the spike") "On your desktop" "Rail"
        # shellcheck disable=SC2046
        picked "$i: both, from the spike" up "$n" -- $(middle "Listy spike" "Drag the base to move the spike") "On your desktop" "Both"
    done
    [ -z "$rail" ] || hold=70
    for i in $(seq 1 "${rail:-0}"); do
        # shellcheck disable=SC2046
        picked "$i: the rail, from the rail" away "$n" -- $(middle "$r" "Drag to move the rail") "On your desktop" "Rail"
        # shellcheck disable=SC2046
        picked "$i: both, from the rail" up "$n" -- $(middle "$r" "Drag to move the rail") "On your desktop" "Both"
    done
    undebug; quit
    return 0
fi
for i in $(seq 1 "${times:-2}"); do
    picked "$i: Off, from the printer" away "~Listy note:" -- 130 90 "On your desktop" "Off"
    picked "$i: notes, from the printer" up "$n" -- 130 90 "On your desktop" "Sticky notes"
    at="$(middle "$n" "Buy index cards")"
    # shellcheck disable=SC2086
    picked "$i: both, from a note" up "Listy rail" -- $at "On your desktop" "Both"
    at="$(middle "$n" "Buy index cards")"
    # shellcheck disable=SC2086
    picked "$i: notes, from a note" away "Listy rail" -- $at "On your desktop" "Sticky notes"
done
# Open for over a minute: everything that says how long there's left is drawn again in it. (Listy's own minute is a minute and up to
# eight seconds.)
hold=70
long() { local what="$1" w="$2" name="$3" at; shift 3; at="$(middle "$w" "$name")"; [ -n "$at" ] || { bad 78 "open over a minute: $what (it isn't there)"; return; }
    # shellcheck disable=SC2086
    picked "open over a minute: $what" "${check[@]}" -- $at "$@"; }
r="Listy rail"; s="Listy spike"
check=(away "~Listy note:"); picked "open over a minute: Off, from the printer" "${check[@]}" -- 130 90 "On your desktop" "Off"
check=(up "$n"); picked "open over a minute: notes, from the printer" "${check[@]}" -- 130 90 "On your desktop" "Sticky notes"
check=(up "$r"); long "both, from a note" "$n" "Buy index cards" "On your desktop" "Both"
check=(away "$n"); long "the rail, from the spike" "$s" "Drag the base to move the spike" "On your desktop" "Rail"
check=(up "$n"); long "both, from the rail" "$r" "Drag to move the rail" "On your desktop" "Both"
check=(up "Listy list"); long "one list, from a note" "$n" "Buy index cards" "On your desktop" "Notes" "One list"
check=(up "$n"); long "one each, from the list" "Listy list" "To do" "On your desktop" "Notes" "One each"
hold=""
try 78 "Listy keeps running" alive
quit
