# A trial, not a check: does a right-click menu stay open for over a minute on this Mac? plain=N: that of a program that has nothing of
# Listy's in it. listy=N: the rail's. When it closes by itself: what macOS wrote down just then.
case " $PARTS " in *" holdmenu "*) ;; *) return 0 ;; esac
. "$HERE/desk.sh"
count() { sed -nE "s/.* $1=([0-9]+) .*/\1/p" <<< " $PARTS "; }
# around TIME: what was written down from three seconds before until a second after.
around() {
    local at; at="$(date -j -f '%Y-%m-%d %H:%M:%S' "$1" +%s)"
    echo "::group::written down around $1"
    log show --start "$(date -r $((at - 3)) '+%Y-%m-%d %H:%M:%S')" --end "$(date -r $((at + 2)) '+%Y-%m-%d %H:%M:%S')" --info --debug --style compact 2>/dev/null > "$WORK/all.txt"
    wc -l < "$WORK/all.txt"
    grep -E "(Listy|plain)\[" "$WORK/all.txt" | cut -c12-250 | head -60; echo "-- others"
    grep -vE "(Listy|plain)\[" "$WORK/all.txt" | grep -iE "frontmost|front process|activat|menu|key focus|keyfocus|orderfront|launched|exec|spawn" | cut -c12-230 | head -70
    echo "::endgroup::"
}
# hold WHAT WHERE…: opens it and looks for over a minute whether it's still there.
hold() {
    local what="$1" x="$2" y="$3" since closed="" n=0; shift 3
    hand "$@" rightat "$x" "$y"; sleep 1
    [ "$(hand "$@" windows | grep -c '^101 ')" -gt 0 ] || { say "  $what: it didn't open"; return; }
    since="$(date +%s)"
    while [ $(($(date +%s) - since)) -lt 70 ]; do
        n="$(hand "$@" windows | grep -c '^101 ')"
        [ "$n" -gt 0 ] || { closed="$(date '+%Y-%m-%d %H:%M:%S')"; break; }
        sleep 0.3
    done
    if [ -z "$closed" ]; then say "  $what: open all the time"; hand key esc esc; else say "  $what: closed by itself after $(($(date +%s) - since)) s, at $closed"; sleep 2; around "$closed"; fi
    sleep 1
}
plain="$(count plain)"; listy="$(count listy)"
# calm=1: without macOS's Spotlight, which this Mac seems to start again and again.
service() { launchctl print "gui/$(id -u)/$1" 2>&1 | grep -E "^	(state|runs|pid|last exit code|last terminating signal|forks) =" | tr -d '\t' | paste -sd' ' -; }
began="$(date '+%Y-%m-%d %H:%M:%S')"
if [ -n "$(count calm)" ]; then launchctl bootout "gui/$(id -u)/com.apple.Spotlight" 2>&1; sleep 2; pgrep -lx Spotlight; fi
say "  at first: Spotlight $(service com.apple.Spotlight); icons $(service com.apple.iconservices.iconservicesagent)"
if [ -n "$plain" ]; then
    quit
    xcrun swiftc -O -o "$WORK/plain" scripts/robot/trial/plain.swift 2>&1 | grep error
    high="$(osascript -e 'tell application "Finder" to get item 4 of (get bounds of window of desktop)' 2>/dev/null)"; high="${high:-1080}"
    "$WORK/plain" > "$WORK/plain.txt" 2>&1 & it=$!
    sleep 3
    for i in $(seq 1 "$plain"); do hold "plain $i" 430 $((high - 400 - 110)) --app plain; done
    echo "::group::what it said"; cat "$WORK/plain.txt"; echo "::endgroup::"
    kill "$it" 2>/dev/null; wait "$it" 2>/dev/null
fi
if [ -n "$listy" ]; then
    desk --demo-desk --demo-desk-view rail --demo-printer; up "Listy rail"
    read -r -a at <<< "$(middle "Listy rail" "Drag to move the rail")"
    for i in $(seq 1 "$listy"); do hold "rail $i" "${at[0]}" "${at[1]}"; done
    quit
fi
say "  at last: Spotlight $(service com.apple.Spotlight); icons $(service com.apple.iconservices.iconservicesagent)"
echo "::group::programs started and ended meanwhile"
log show --start "$began" --info --style compact --predicate 'process == "launchd" AND (eventMessage CONTAINS "Successfully spawned" OR eventMessage CONTAINS "exited")' 2>/dev/null | grep -E "gui/$(id -u)/" | grep -v "application.local" | cut -c12-210 | grep -iE "spotlight|iconserv|dock|controlcenter|systemui|notificationcenter|textinput|windowmanager|loginwindow|universalaccess|siri|wallpaper" | head -150
echo "::endgroup::"
try T1 "the trial ran" true
