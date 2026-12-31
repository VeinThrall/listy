#!/bin/bash
# Tries everything a person can do in Listy, with real clicks and keys, on one of GitHub's Macs. For each thing it says ok or
# FAIL, with the line's number in the written list, and it keeps pictures. Never run this on your own Mac: it empties
# Listy's data there, and it clicks.
#   ./scripts/robot/try.sh build/Listy.app "today tasks"      (or: all, or: look, which only prints what's on every screen)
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

# MARK: What the parts use

passed=0; failed=0
say() { echo "$*" | tee -a "$OUT/results.txt"; waits; }
# With "waits" among the parts Listy says what its window waited for, and that's printed under each thing that was tried. Then
# everything's pressed with the pointer, the way a person does it. (For measuring only.)
WAITS=""; heard=0
if [[ " $PARTS " == *" waits "* ]]; then WAITS="--demo-waits"; export HAND_POINTS=1; fi
if [[ " $PARTS " == *" still "* ]]; then WAITS="--demo-waits --demo-try still"; fi
waits() {
    [ -n "$WAITS" ] || return 0
    local now; now="$(cat "$EVENTS" 2>/dev/null | wc -l | tr -d ' ')"
    [ "$now" -ge "$heard" ] || heard=0
    tail -n "+$((heard + 1))" "$EVENTS" | grep "^SLOW" | cut -c1-1600 | sed 's/^/        /' | tee -a "$OUT/results.txt"
    heard="$now"
}
# good LINE WHAT: it worked.   bad LINE WHAT: it didn't, with a picture of the screen and what's on it.
good() { passed=$((passed + 1)); say "  ok   [$1] $2${why:+ $why}"; }
bad() {
    failed=$((failed + 1)); say "  FAIL [$1] $2${why:+ ($why)}"
    shot "fail-$failed-$1" 1100
    hand tree > "$OUT/fail-$failed-$1.txt" 2>/dev/null
    echo "::group::what was on the screen"; head -150 "$OUT/fail-$failed-$1.txt"; echo "::endgroup::"
}
# try LINE WHAT COMMAND…: whether that command works.
why=""
try() {
    local n="$1" what="$2" code; shift 2
    "$@" > /dev/null 2> "$WORK/why.txt"; code=$?
    why="$(tail -1 "$WORK/why.txt")"
    if [ $code -eq 0 ]; then good "$n" "$what"; else bad "$n" "$what"; fi
    why=""
}
is() { [ "$1" = "$2" ] || { echo "it's “$1”, not “$2”" >&2; return 1; }; }
has() { [[ "$1" == *"$2"* ]] || { echo "“$2” isn't in “${1:0:300}”" >&2; return 1; }; }
hasnt() { [[ "$1" != *"$2"* ]] || { echo "“$2” is in it" >&2; return 1; }; }
# there NAME [SECONDS] [--in WINDOW …]: it comes.   gone: it goes.
there() { hand wait "$1" "${2:-6}" "${@:3}"; }
gone() { hand gone "$1" "${2:-6}" "${@:3}"; }
# Opens a task's ⋯ menu and picks something in it (and in the menu that opens from that).
menu() { local t="$1"; shift; hand press --by "~$t" --role menubutton "More" && sleep 0.7 && hand choose "$@" && sleep 0.5; }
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
    waits; heard=0
    : > "$EVENTS"
    open -n "$APP" --args -ApplePersistenceIgnoreState YES --demo ${WAITS} "$@"
    for _ in $(seq 1 40); do PID="$(pgrep -n -x Listy)" && break; sleep 0.25; done
    sleep 3
    alive || return 1
}
alive() { [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null || { echo "Listy isn't running" >&2; return 1; }; }

part() { [[ " $PARTS " == *" all "* || " $PARTS " == *" $1 "* ]]; }
for f in "$HERE"/parts/*.sh; do
    name="$(basename "$f" .sh)"; name="${name#*-}"
    if [ "$name" = look ]; then [[ " $PARTS " == *" look "* ]] || continue; else part "$name" || continue; fi
    say "== $name"
    # shellcheck disable=SC1090
    . "$f"
    if [ -n "$PID" ] && ! kill -0 "$PID" 2>/dev/null; then why="it had stopped by the end"; bad "$name" "Listy keeps running"; python3 scripts/crashdump.py; why=""; fi
    quit
done

echo
say "$passed worked, $failed didn't."
[ "$failed" -eq 0 ]
