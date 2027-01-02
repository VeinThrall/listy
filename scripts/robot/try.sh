#!/bin/bash
# Tries everything a person can do in Listy, with real clicks and keys, on one of GitHub's Macs. For each thing it says ok or
# FAIL, with the line's number in the written list, and it keeps pictures. Never run this on your own Mac: it empties
# Listy's data there, and it clicks.
#   ./scripts/robot/try.sh build/Listy.app "today tasks"      (or: all, or: look, which only prints what's on every screen)
#   "motion today tasks": with Reduce Motion off from the start, as on most people's Macs. (GitHub's have it on.)
set -uo pipefail
[ -n "${GITHUB_ACTIONS:-}" ] || { echo "Only on GitHub's Macs: it clicks, types, and empties Listy's data."; exit 1; }
cd "$(dirname "$0")/../.." || exit 1
APP="$(cd "${1:?app}" && pwd)"
PARTS="${2:-all}"
HERE="$PWD/scripts/robot"
OUT="$PWD/robot-results"
WORK="$(mktemp -d)"
EVENTS="$(getconf DARWIN_USER_TEMP_DIR)listy-demo-events.log"
mkdir -p "$OUT"
: > "$OUT/results.txt"

echo "::group::The hand"
swiftc -O "$HERE/hand.swift" -o "$WORK/hand" || exit 1
swiftc -O "$HERE/invite.swift" -o "$WORK/invite" || exit 1
hand() { "$WORK/hand" "$@"; }
hand may
echo "::endgroup::"

# macOS's Spotlight crashes on these Macs every minute to every ten, because they can't make icons, and is started again. Each time macOS
# closes whatever menu is open, in every app (tried with a program of 40 lines: 4 of 4 times, and never without Spotlight). So it stays away.
launchctl bootout "gui/$(id -u)/com.apple.Spotlight" 2>&1 | head -2
echo "Spotlight: $(pgrep -x Spotlight | wc -l | tr -d ' ') running"

# MARK: What the parts use

passed=0; failed=0
say() { echo "$*" | tee -a "$OUT/results.txt"; }
# good LINE WHAT: it worked.   bad LINE WHAT: it didn't, with a picture of the screen and what's on it.
good() { passed=$((passed + 1)); say "  ok   [$1] $2${why:+ $why}"; }
bad() {
    failed=$((failed + 1)); say "  FAIL [$1] $2${why:+ ($why)}"
    shot "fail-$failed-$1" 1100
    hand tree > "$OUT/fail-$failed-$1.txt" 2>/dev/null
    [ -s "$WORK/told.txt" ] && { echo "what the hand said: $(tail -20 "$WORK/told.txt" | cut -c1-200)"; }
    echo "::group::what was on the screen"; head -150 "$OUT/fail-$failed-$1.txt"; echo "::endgroup::"
    # Listy stopped by itself: why, once. (macOS takes up to half a minute to write it down.)
    if [ -n "${PID:-}" ] && ! kill -0 "$PID" 2>/dev/null && [ "$PID" != "${told:-}" ]; then
        told="$PID"
        for _ in $(seq 1 25); do
            [ -n "$(find "$HOME/Library/Logs/DiagnosticReports" -name "Listy*" -mmin -1 2>/dev/null)" ] && break
            sleep 1
        done
        python3 scripts/crashdump.py
    fi
}
# try LINE WHAT COMMAND…: whether that command works.
why=""
try() {
    local n="$1" what="$2" code; shift 2
    "$@" > "$WORK/told.txt" 2> "$WORK/why.txt"; code=$?
    why="$(tail -1 "$WORK/why.txt")"
    if [ $code -eq 0 ]; then good "$n" "$what"; else bad "$n" "$what"; fi
    why=""; rm -f "$WORK/told.txt"
}
is() { [ "$1" = "$2" ] || { echo "it's “$1”, not “$2”" >&2; return 1; }; }
has() { [[ "$1" == *"$2"* ]] || { echo "“$2” isn't in “${1:0:300}”" >&2; return 1; }; }
hasnt() { [[ "$1" != *"$2"* ]] || { echo "“$2” is in it" >&2; return 1; }; }
# there NAME [SECONDS] [--in WINDOW …]: it comes.   gone: it goes.
there() { hand wait "$1" "${2:-6}" "${@:3}"; }
gone() { hand gone "$1" "${2:-6}" "${@:3}"; }
# Opens a task's ⋯ menu and picks something in it (and in the menu that opens from that).
menu() { local t="$1"; shift; hand press --by "~$t" --role menubutton "More" && sleep 0.7 && hand choose "$@" && sleep 0.5; }
# when DAYS [HOUR]: how a ticket says that day, so many days from now ("Mon Jan 4, 8:00 AM"). (The samples are in Manila.)
manila() { TZ=Asia/Manila date "$@"; }
when() { manila -v"$(printf '%+d' "$1")d" -v"${2:-8}H" -v0M "+%a %b %-d, %-I:%M %p"; }
event() { for _ in $(seq 1 24); do grep -q "$1" "$EVENTS" 2>/dev/null && return 0; sleep 0.25; done; echo "no “$1” happened" >&2; return 1; }

# A picture of the whole screen, into the log too.
shot() {
    screencapture -x "$WORK/shot.png" 2>/dev/null || return 0
    sips -Z "${2:-1000}" -s format jpeg -s formatOptions 60 "$WORK/shot.png" --out "$OUT/$1.jpg" >/dev/null 2>&1 || return 0
    echo "SCREENSHOT-BEGIN $1"; base64 -b 120 -i "$OUT/$1.jpg"; echo "SCREENSHOT-END $1"
}
PID=""
quit() {
    [ -n "$PID" ] && kill "$PID" 2>/dev/null
    for _ in $(seq 1 20); do [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null || break; sleep 0.2; done
    PID=""
}
# start ARGS…: Listy with sample tasks, and its window in front.
start() {
    quit
    : > "$EVENTS"
    # (LOAD: something that's loaded into the walk's copy of Listy, see 90-wander.sh.)
    open -n ${LOAD:+--env "DYLD_INSERT_LIBRARIES=$LOAD" --env "LISTY_THROWN=$WORK/who-threw.txt"} "$APP" --args -ApplePersistenceIgnoreState YES --demo "$@"
    for _ in $(seq 1 40); do PID="$(pgrep -n -x Listy)" && break; sleep 0.25; done
    sleep 3
    alive || return 1
}
alive() { [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null || { echo "Listy isn't running" >&2; return 1; }; }

# What a sample says Listy was busy with: Listy's own functions on the main thread, and what they all ended in. The number in
# front is in how many of the pictures (one each millisecond) it was there. The whole tree is too wide and too long to print.
busy() {
    grep -m1 -E "^ +[0-9]+ Thread_" "$1"
    echo "Listy's own:"
    awk '/^ +[0-9]+ Thread_/ { n++ } n > 1 || /^Total number/ { exit } /\(in Listy\)/' "$1" \
        | sed -E 's/^[^0-9]*([0-9]+) +/\1 /; s/  \[0x[0-9a-f,x.]+\]//' | sort -rn | awk '!seen[$0]++' | head -45 | cut -c1-260
    echo "Most of the time it was here:"
    # (The first way down the tree is the one it was on most. Its end says what it waited for.)
    awk '/^ +[0-9]+ Thread_/ { n++; if (n > 1) exit; next } n == 1 { match($0, /[0-9]/); if (RSTART <= deep) exit; deep = RSTART; print }' "$1" \
        | sed -E 's/^[^0-9]*([0-9]+) +/   \1 /; s/  \[0x[0-9a-f,x.]+\]//' | tail -24 | cut -c1-170
    echo "All of it ended in:"
    grep -A25 "^Sort by top of stack" "$1" | tail -n +2 | cut -c1-160
}

# debugger [PID [COMMAND…]]: watches that Listy, or the next one that opens: a layout in the middle of a layout, what's thrown, and where it
# crashes. undebug: lets go of it, and says what there was.
debugger() {
    rm -f "$WORK/lldb"; mkfifo "$WORK/lldb"
    lldb < "$WORK/lldb" > "$WORK/debug.txt" 2>&1 &
    exec 9> "$WORK/lldb"
    if [ -n "${1:-}" ]; then echo "process attach --pid $1" >&9; else echo "process attach --name Listy --waitfor" >&9; fi
    cat >&9 <<'LLDB'
breakpoint set -n _NSDetectedLayoutRecursion -G true -C "bt 90"
breakpoint set -n objc_exception_throw -G true -C "expression -l objc -O -- (id)$arg1" -C "bt 150"
breakpoint set -n _os_log_fault_impl -G true -C "bt 90"
LLDB
    [ $# -lt 2 ] || printf '%s\n' "${@:2}" >&9
    echo continue >&9
}
undebug() {
    [ -p "$WORK/lldb" ] || return 0
    # (Still held by the debugger? Then it has crashed there, and this says where.)
    printf 'thread info\nbt 150\nimage lookup -a $pc\n' >&9; sleep 8; printf 'detach\nquit\n' >&9; exec 9>&-; sleep 2; rm -f "$WORK/lldb"
    echo "::group::in the debugger"; python3 -I "$HERE/faults.py" debugger < "$WORK/debug.txt"; echo "::endgroup::"
}

# What SwiftUI and macOS complained about since then (a time), each once, with how often.
complaints() {
    log show --start "$1" --style compact --predicate "process == 'Listy' AND (eventMessage CONTAINS 'Publishing changes' OR eventMessage CONTAINS 'Modifying state' OR eventMessage CONTAINS 'cycle detected' OR eventMessage CONTAINS 'Update Constraints in Window passes' OR eventMessage CONTAINS 'layoutSubtreeIfNeeded' OR eventMessage CONTAINS 'NaN')" 2>/dev/null \
        | tail -n +2 | sed -E 's/^[0-9-]+ [0-9:.]+ +//; s/Listy\[[0-9:a-f]+\]//; s/0x[0-9a-f]+/0x…/g' | cut -c1-220 | sort | uniq -c | sort -rn | head -6
}

part() { [[ " $PARTS " == *" all "* || " $PARTS " == *" $1 "* ]]; }
if [[ " $PARTS " == *" motion "* ]]; then ./scripts/usual-mac.sh; USUAL=1; fi
for f in "$HERE"/parts/*.sh; do
    name="$(basename "$f" .sh)"; name="${name#*-}"
    if [ "$name" = look ]; then [[ " $PARTS " == *" look "* ]] || continue; else part "$name" || continue; fi
    say "== $name"; since="$(date '+%Y-%m-%d %H:%M:%S')"
    # shellcheck disable=SC1090
    . "$f"
    if [ -n "$PID" ] && ! kill -0 "$PID" 2>/dev/null; then why="it had stopped by the end"; bad "$name" "Listy keeps running"; why=""; fi
    said="$(complaints "$since")"; [ -z "$said" ] || { echo "::group::complaints in $name"; echo "$said"; echo "::endgroup::"; }
    quit
done

echo
say "$passed worked, $failed didn't."
[ "$failed" -eq 0 ]
