# How long Listy doesn't answer after a click: the first time, and the times after that. A sample that began before the first
# click says what it was busy with. GitHub's Macs draw without a graphics chip, so compare these numbers with each other, and
# with those of another version on the same kind of Mac.
#   Not part of "all".
case " $PARTS " in *" waits "*) ;; *) return 0 ;; esac
# waits WHAT TIMES HAND-ARGUMENTS…: clicks it that many times. A menu is closed again with esc.
waits() {
    local what="$1" times="$2" i ms all=""; shift 2
    hand show "${@: -1}" > /dev/null 2>&1; sleep 0.5
    for i in $(seq 1 "$times"); do
        if [ "$i" -eq 1 ]; then sample "$PID" 5 -mayDie -file "$WORK/waits.txt" > /dev/null 2>&1 & sleep 2; fi
        ms="$(hand opens "$@" 2>&1)"; all="$all $ms"
        case "$*" in *menubutton*|*popupbutton*) hand key esc ;; esac
        wait %% 2>/dev/null; sleep 1
        if [ "$i" -eq 1 ] && [ "${ms//[^0-9]/}" = "$ms" ] && [ "${ms:-0}" -ge 700 ]; then echo "::group::$what, $ms ms"; busy "$WORK/waits.txt"; echo "::endgroup::"; fi
    done
    say "  $what:$all ms"
}
zones() { if hand find --role menubutton "Time zone" > /dev/null 2>&1; then waits "$1" 4 --role menubutton "Time zone"; else waits "$1" 4 --role popupbutton "Asia/Manila"; fi; }
start --demo-settings general
zones "time zones, the first menu of all"
waits "the shortcut, after them" 4 --role popupbutton --by "Shortcut" "~⌃⌥"
start --demo-settings general
waits "the shortcut, the first menu of all" 4 --role popupbutton --by "Shortcut" "~⌃⌥"
zones "time zones, after it"
for desk in "" "--demo-desk --demo-desk-view both"; do
    # shellcheck disable=SC2086
    start --demo-page today --demo-settings look $desk
    for round in 1 2; do
        for room in "Corner café" "Green kitchen" "Pastry case" "Evening café" "Kitchen"; do waits "room $round, $room${desk:+ (desktop)}" 1 --in "Look" --role button "$room"; done
    done
done
try W6 "Listy keeps running" alive
