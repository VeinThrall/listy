#!/bin/bash
# How light Listy is on this Mac, with sample data only: opening it, every page, scrolling, typing, finishing tasks, and what it
# uses while nobody touches it. (GitHub's Macs are several times slower than yours: compare numbers with each other.)
#   ./scripts/speed.sh "build/Listy.app" window|desk|cooking|burn|spots|more|waits|finish|pieces ["before/Listy.app"]
# With an earlier app as well the two take turns on the same Mac, so what's different is Listy and not the Mac.
set -uo pipefail
APP="${1:?app}"; PART="${2:-window}"; BEFORE="${3:-}"
OUT="build/speed"; mkdir -p "$OUT"
HERE="$(dirname "$0")"
"$HERE/usual-mac.sh"
ID="$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$APP/Contents/Info.plist")"
EVENTS="$(getconf DARWIN_USER_TEMP_DIR)listy-demo-events.log"
GO="$(getconf DARWIN_USER_TEMP_DIR)listy-demo-go"

# What a program has used so far, or in the next so many seconds: processor time, how often it woke up, memory and what it wrote.
cat > "$OUT/cost.swift" <<'SWIFT'
import Darwin
import Foundation
func used(_ pid: Int32) -> rusage_info_v4? {
    var i = rusage_info_v4()
    let ok = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) } }
    return ok == 0 ? i : nil
}
var base = mach_timebase_info_data_t()
mach_timebase_info(&base)
func ms(_ i: rusage_info_v4) -> Double { Double(i.ri_user_time + i.ri_system_time) * Double(base.numer) / Double(base.denom) / 1_000_000 }
let a = CommandLine.arguments
guard a.count > 1, let pid = Int32(a[1]), let one = used(pid) else { print("gone"); exit(1) }
let mb = { (n: UInt64) in String(format: "%.0f MB", Double(n) / 1_048_576) }
if a.count > 2, let seconds = Double(a[2]) {
    let screen = a.count > 3 ? Int32(a[3]).flatMap(used) : nil
    Thread.sleep(forTimeInterval: seconds)
    guard let two = used(pid) else { print("gone"); exit(1) }
    let minute = 60 / seconds
    print(String(format: "per minute: processor %.0f ms, woke up %.0f times, wrote %.0f KB", (ms(two) - ms(one)) * minute,
                 Double(two.ri_pkg_idle_wkups + two.ri_interrupt_wkups - one.ri_pkg_idle_wkups - one.ri_interrupt_wkups) * minute,
                 Double(two.ri_diskio_byteswritten - one.ri_diskio_byteswritten) / 1024 * minute), terminator: "")
    if let screen, let then = Int32(a[3]).flatMap(used) { print(String(format: ", the screen's own processor time %.0f ms", (ms(then) - ms(screen)) * minute), terminator: "") }
    print(", memory " + mb(two.ri_phys_footprint))
} else {
    print("memory " + mb(one.ri_phys_footprint) + ", at most " + mb(one.ri_lifetime_max_phys_footprint) + String(format: ", processor %.0f ms so far", ms(one)))
}
SWIFT
swiftc -O "$OUT/cost.swift" -o "$OUT/cost" 2>&1 | grep "error" | head -5

# (On GitHub's Macs any Listy may be closed. On your own, yours stays open: only the one that was opened here is closed.)
PID=""
quit() {
    if [ "${GITHUB_ACTIONS:-}" = "true" ]; then pkill -x Listy; elif [ -n "$PID" ]; then kill "$PID"; fi >/dev/null 2>&1
    for _ in $(seq 1 30); do [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null || break; sleep 0.2; done
    PID=""
}
begin() { # begin APP args…: opens it as if for the first time, and leaves its number in PID
    local app="$1" there p; shift
    quit; sleep 1; rm -f "$EVENTS"
    [ "${GITHUB_ACTIONS:-}" != "true" ] || { defaults delete "$ID"; defaults delete local.listy.demo; } >/dev/null 2>&1
    there=" $(pgrep -x Listy | tr '\n' ' ')"
    open -n "$app" --args --demo "$@"
    for _ in $(seq 1 100); do
        for p in $(pgrep -x Listy); do [[ "$there" == *" $p "* ]] || PID="$p"; done
        [ -n "$PID" ] && return 0
        sleep 0.1
    done
    echo "It didn't open."
}
over() { # waits until the tour is over
    for _ in $(seq 1 "${1:-400}"); do
        grep -q "SPEED over" "$EVENTS" 2>/dev/null && return 0
        kill -0 "$PID" 2>/dev/null || { echo "STOPPED"; python3 "$HERE/crashdump.py"; return 1; }
        sleep 1
    done
    echo "It took too long."
}
tour() { # tour WHO APP NAME parts args…
    local who="$1" app="$2" name="$3" parts="$4"; shift 4
    begin "$app" --demo-speed "$parts" "$@"
    over
    grep "^SPEED" "$EVENTS" | grep -v "over$" | sed "s/^SPEED /$who | $name | /"
    echo "$who | $name | $("$OUT/cost" "$PID")"
}
rest() { # rest WHO APP NAME args…: half a minute of nothing (LOOK: that many seconds of it, after SETTLE seconds)
    local who="$1" app="$2" name="$3" look="${LOOK:-30}"; shift 3
    begin "$app" "$@"
    sleep "${SETTLE:-14}"
    echo "$who | at rest, $name | $(sudo -n "$OUT/cost" "$PID" "$look" "$(pgrep -x WindowServer | head -1)" 2>/dev/null || "$OUT/cost" "$PID" "$look")"
}
spots() { # spots NAME SECONDS WAIT args…: which parts of Listy the time goes to
    local name="$1" seconds="$2" wait="$3"; shift 3
    quit
    if [ "$wait" != "0" ]; then
        begin "$APP" "$@"
        sleep "$wait"
        sample "$PID" "$seconds" 1 -mayDie -file "$OUT/$name.txt" >/dev/null 2>&1
    else
        # From its very first line: `sample` waits for it to open, and it waits there until that's looking.
        rm -f "$GO"
        sample Listy "$((seconds + 5))" 1 -wait -mayDie -file "$OUT/$name.txt" >/dev/null 2>&1 &
        local looking=$!
        sleep 3
        begin "$APP" --demo-hold "$@"
        sleep 5
        touch "$GO"
        wait "$looking"
        rm -f "$GO"
    fi
    echo "=== $name"
    xcrun swift-demangle --simplified < "$OUT/$name.txt" | python3 "$HERE/hotspots.py"
}
both() { # the same with each app, taking turns
    local what="$1"; shift
    [ -z "$BEFORE" ] || "$what" before "$BEFORE" "$@"
    "$what" now "$APP" "$@"
}

ALL="pages,scroll,typing,finish,minute,setting,resize,rest"
case "$PART" in
    window)
        both tour "few tasks" "$ALL" --demo-page today
        both tour "a year" "$ALL" --demo-page today --demo-year
        both tour "a year, café" "$ALL" --demo-page today --demo-year --demo-rail-look cafe
        ;;
    desk)
        for app in "$BEFORE" "$APP"; do
            [ -n "$app" ] || continue
            echo "size of $app: $(du -sk "$app" | cut -f1) KB"; du -sk "$app/Contents/MacOS" "$app"/Contents/Resources/* | sort -rn | head -8
        done
        for n in 1 2 3; do both tour "opening $n" "none" --demo-page today --demo-year; done
        both rest "the window" --demo-page today --demo-year
        both rest "the window and all the paper" --demo-page today --demo-year --demo-desk --demo-desk-view both --demo-printer
        both rest "only the paper" --demo-page today --demo-year --demo-desk --demo-desk-view both --demo-printer --demo-desk-only
        both rest "the timer running" --demo-page today --demo-cook
        both rest "only the menu bar" --demo-page today --demo-desk-only
        both tour "desktop" "desk" --demo-page today --demo-year --demo-desk --demo-desk-view both --demo-printer --demo-desk-only
        ;;
    cooking)
        # While you study: a task you've started on (its flame), and the focus timer running.
        LOOK=12 SETTLE=9
        both rest "a started task, on Today" --demo-page today --demo-year --demo-started
        both rest "a started task, on Tasks" --demo-page orders --demo-year --demo-started
        both rest "the timer running, on Tasks" --demo-page orders --demo-year --demo-timer
        both rest "the timer's own page" --demo-page orders --demo-year --demo-timer --demo-cook
        both rest "the timer running, only the menu bar" --demo-page today --demo-year --demo-timer --demo-desk-only
        both rest "the timer running, the rail on the desktop" --demo-page today --demo-year --demo-timer --demo-desk --demo-desk-view rail --demo-desk-only
        ;;
    burn)
        # Done tickets on fire: on the spike, and a sticky note on the desktop. (And tasks finished with no fire at all.)
        both tour "the spike" "burn" --demo-page orders --demo-speed-times 3 --demo-speed-line
        both tour "the spike, a year" "burn" --demo-page orders --demo-year --demo-speed-times 3 --demo-speed-line
        both tour "no fire, a year" "finish" --demo-page orders --demo-year --demo-spike 0 --demo-speed-times 5 --demo-speed-line
        both tour "desktop" "desk" --demo-page today --demo-desk --demo-desk-view notes --demo-desk-only --demo-speed-line
        spots "burn" 13 11 --demo-page orders --demo-speed burn --demo-speed-times 2
        ;;
    spots)
        spots "opening" 12 0 --demo-page today --demo-year
        spots "opening-cafe" 12 0 --demo-page orders --demo-year --demo-rail-look cafe
        spots "pages" 20 10 --demo-year --demo-speed pages --demo-speed-times 9
        spots "finish" 14 10 --demo-year --demo-speed finish --demo-speed-times 5
        spots "minute" 8 10 --demo-year --demo-speed minute --demo-speed-times 20
        spots "setting" 16 10 --demo-year --demo-speed setting --demo-speed-times 8
        spots "typing" 5 12 --demo-year --demo-speed typing
        spots "scroll" 16 10 --demo-year --demo-speed scroll --demo-speed-times 2
        ;;
    more)
        spots "resize" 16 10 --demo-year --demo-speed resize --demo-speed-on today --demo-speed-times 9
        spots "resize-orders" 12 10 --demo-year --demo-speed resize --demo-speed-on orders --demo-speed-times 9
        spots "finish-cafe" 14 10 --demo-year --demo-speed finish --demo-speed-times 5 --demo-rail-look cafe
        spots "minute-cafe" 10 10 --demo-year --demo-speed minute --demo-speed-on orders --demo-speed-times 20 --demo-rail-look cafe
        spots "resize-cafe" 16 10 --demo-year --demo-speed resize --demo-speed-on orders --demo-speed-times 9 --demo-rail-look cafe
        spots "scroll-orders" 14 10 --demo-year --demo-speed scroll --demo-speed-on orders --demo-speed-times 9
        spots "scroll-cafe" 14 10 --demo-year --demo-speed scroll --demo-speed-on orders --demo-speed-times 9 --demo-rail-look cafe
        spots "desk" 24 10 --demo-page today --demo-year --demo-desk --demo-desk-view both --demo-printer --demo-desk-only --demo-speed desk
        ;;
    waits)
        # Going to another page: what the window waits for.
        both tour "few tasks" "pages,pages,finish" --demo-page today --demo-speed-line
        both tour "few tasks, café" "pages,finish" --demo-page today --demo-rail-look cafe --demo-speed-line
        spots "report-and-connections" 14 10 --demo-speed pages --demo-speed-on report --demo-speed-times 9
        ;;
    finish)
        # Finishing a task: which part of it costs what, and what the window waits for.
        both tour "few tasks" "finish" --demo-page orders --demo-speed-times 4 --demo-speed-line
        both tour "a year" "finish" --demo-page orders --demo-year --demo-speed-times 4 --demo-speed-line
        both tour "a year, café" "finish" --demo-page orders --demo-year --demo-rail-look cafe --demo-speed-times 4 --demo-speed-line
        spots "finish-few" 13 8 --demo-speed finish --demo-speed-times 5
        spots "finish-a-year" 13 9 --demo-year --demo-speed finish --demo-speed-times 5
        ;;
    apart)
        # Finishing a task, and the fire: with the spike (or the jar) in the page's own view again ("together"), and with
        # tickets that don't move as one piece ("loose").
        for t in nothing together loose together,loose nothing; do
            tour now "$APP" "a year, $t" "finish" --demo-page orders --demo-year --demo-speed-times 5 --demo-speed-line --demo-try "$t"
        done
        for t in nothing together nothing; do
            tour now "$APP" "a year, café, $t" "finish" --demo-page orders --demo-year --demo-rail-look cafe --demo-speed-times 5 --demo-speed-line --demo-try "$t"
        done
        for t in nothing together nothing; do
            tour now "$APP" "the spike burns, a year, $t" "burn" --demo-page orders --demo-year --demo-speed-times 3 --demo-speed-line --demo-try "$t"
        done
        for t in nothing together nothing; do
            tour now "$APP" "going to Tasks, a year, $t" "pages" --demo-page today --demo-speed-on orders --demo-year --demo-speed-times 4 --demo-try "$t"
        done
        spots "finish-apart" 13 9 --demo-year --demo-speed finish --demo-speed-times 5
        ;;
    springs)
        # Finishing a task, and the fire: with springs that go on for as long as macOS works on them ("longsprings"), and with
        # a spike that changes bit by bit along with the page ("bits").
        for t in nothing longsprings bits nothing longsprings bits; do
            tour now "$APP" "a year, $t" "finish" --demo-page orders --demo-year --demo-speed-times 5 --demo-speed-line --demo-try "$t"
        done
        for t in nothing longsprings nothing; do
            tour now "$APP" "a year, café, $t" "finish" --demo-page orders --demo-year --demo-rail-look cafe --demo-speed-times 5 --demo-speed-line --demo-try "$t"
        done
        for t in nothing longsprings bits nothing; do
            tour now "$APP" "the spike burns, a year, $t" "burn" --demo-page orders --demo-year --demo-speed-times 3 --demo-speed-line --demo-try "$t"
        done
        ;;
    days)
        # The calendar: a week, a month, further on and back, with a school year in it, and what takes the time in a month.
        for l in kitchen cafe; do tour now "$APP" "a year, $l" "days" --demo-page calendar --demo-year --demo-rail-look $l --demo-speed-times 3; done
        tour now "$APP" "few tasks" "days" --demo-page calendar --demo-speed-times 2
        spots "days" 12 10 --demo-page calendar --demo-year --demo-speed days --demo-speed-times 3
        ;;
    month)
        # What a month costs, with something left out each time ("rows": stacks instead of a lazy grid).
        for t in nothing rows nohelp plain nonames nocard nochips nothing; do
            tour now "$APP" "a year, $t" "days" --demo-page calendar --demo-year --demo-speed-times 2 --demo-try "$t"
        done
        ;;
    calspots)
        # Where the time goes when you go from month to month and week to week.
        spots "days" 16 10 --demo-page calendar --demo-year --demo-speed days --demo-speed-times 9
        spots "days-few" 14 8 --demo-page calendar --demo-speed days --demo-speed-times 9
        ;;
    pane)
        # The calendar when the whole window follows its day ("oldday", as before), and with a week whose days stay where they
        # are as well ("weekplace").
        for t in nothing oldday weekplace nothing oldday weekplace; do
            tour now "$APP" "a year, $t" "days" --demo-page calendar --demo-year --demo-speed-times 2 --demo-try "$t"
        done
        ;;
    flat)
        # A month whose days stay where they are when you go on to the next ("byplace"), and with flatter strips ("flat").
        for t in nothing byplace flat byplace,flat nothing byplace,flat; do
            tour now "$APP" "a year, $t" "days" --demo-page calendar --demo-year --demo-speed-times 2 --demo-try "$t"
        done
        ;;
    general)
        # Settings on General: opened, with three settings changed, and closed. "asks" and "oldzones": how it was before.
        for t in nothing asks oldzones nozones nothing asks oldzones nozones; do tour now "$APP" "$t" "general" --demo-page connections --demo-speed-times 2 --demo-try "$t"; done
        ;;
    pieces)
        # What each thing on a page costs.
        tour now "$APP" "pieces" "pieces" --demo-page today --demo-year
        ;;
esac
quit
