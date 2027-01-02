# What the desktop's parts share (40 to 49).
# (A click on the wallpaper mustn't push windows aside here, and macOS's tip about that would lie over the paper.)
if [ "$(defaults read com.apple.WindowManager EnableStandardClickToShowDesktop 2>/dev/null)" != 0 ]; then
    defaults write com.apple.WindowManager EnableStandardClickToShowDesktop -bool false
    killall WindowManager 2>/dev/null; sleep 2
fi
# (Nor may a Finder window of an earlier part lie over it: paper on the desktop is behind every window.)
osascript -e 'tell application "Finder" to close every window' > /dev/null 2>&1
# (GitHub's Macs come with Reduce Motion on. Here things fly and slide, as on most Macs.)
[ -n "${USUAL:-}" ] || { ./scripts/usual-mac.sh; USUAL=1; }
# desk ARGS…: only the paper, without Listy's window.
# others: closes whatever other program is open, and says which. (A click on paper that's behind the Dock opens one, and its
# window then lies over everything that's tried after.)
others() {
    local pid path
    ps -axo pid=,comm= | grep -E "/Applications/(Utilities/)?[^/]+\.app/Contents/MacOS/[^/]+$" | grep -v "Listy" | while read -r pid path; do
        kill "$pid" 2>/dev/null && echo "closed: ${path##*/}"
    done
}
desk() { others; menus; start --demo-page today --demo-desk-only "$@" || return 1; sleep 1.5; }
# win NAME: where the window with that name is: "x y width height". (~ in front: a part of its name.)
win() {
    local want="$1"
    hand windows | while read -r _ x y w h name; do
        case "$want" in "~"*) [[ "$name" == *"${want#\~}"* ]] ;; *) [ "$name" = "$want" ] ;; esac && { echo "$x $y $w $h"; break; }
    done
}
up() { for _ in $(seq 1 24); do [ -n "$(win "$1")" ] && return 0; sleep 0.25; done; echo "no window “${1}”" >&2; return 1; }
away() { for _ in $(seq 1 24); do [ -z "$(win "$1")" ] && return 0; sleep 0.25; done; echo "“${1}” is still there" >&2; return 1; }
# paper PLACE: how many windows there are with this in their names.
papers() { hand windows | grep -c "$1"; }
# pile HOW_MANY: waits until there are that many notes. (The first start on a fresh Mac takes a while.)
pile() { for _ in $(seq 1 80); do [ "$(papers "Listy note:")" -ge "$1" ] && return 0; sleep 0.5; done; echo "only $(papers "Listy note:") notes" >&2; return 1; }
# near "x y …" "x y …" SLACK: whether two windows are in the same place.
near() {
    local a b; read -r -a a <<< "$1"; read -r -a b <<< "$2"
    [ "${#a[@]}" -ge 2 ] && [ "${#b[@]}" -ge 2 ] || { echo "from “${1}” to “${2}”" >&2; return 1; }
    local dx=$((a[0] - b[0])) dy=$((a[1] - b[1])) s="${3:-3}"
    [ "${dx#-}" -le "$s" ] && [ "${dy#-}" -le "$s" ] || { echo "it's at ${b[0]},${b[1]}, not ${a[0]},${a[1]}" >&2; return 1; }
}
# between LOW N HIGH.
between() { [ "$2" -gt "$1" ] && [ "$2" -lt "$3" ]; }
# moved "x y …" DX DY: where that would be, moved so far.
moved() { local a; read -r -a a <<< "$1"; echo "$((a[0] + $2)) $((a[1] + $3))"; }
# pick X Y ITEM [ITEM…]: a right-click there, and then the menu's items, one inside the other.
pick() {
    local x="$1" y="$2"; shift 2
    hand rightat "$x" "$y"; sleep 0.8
    hand choose "$@" >> "$WORK/menus.txt" || { hand key esc esc; return 1; }
    sleep 0.6
}
# What the menus had to be asked with the keyboard, for the log.
menus() { [ -s "$WORK/menus.txt" ] && cat "$WORK/menus.txt"; rm -f "$WORK/menus.txt"; }
# middle WINDOW NAME: the middle of something in that window.
middle() { local f; read -r -a f <<< "$(hand find --in "$1" "$2")"; [ "${#f[@]}" -eq 4 ] && echo "$((f[0] + f[2] / 2)) $((f[1] + f[3] / 2))"; }
# on WINDOW NAME ITEM…: the same as pick, on something in a window.
on() { local at; read -r -a at <<< "$(middle "$1" "$2")"; [ "${#at[@]}" -eq 2 ] || { echo "“${2}” isn't in “${1}”" >&2; return 1; }; shift 2; pick "${at[0]}" "${at[1]}" "$@"; }
events() { grep -c "$1" "$EVENTS"; }
# bare: a place on the desktop with nothing on it. A click there puts the pen down.
bare() { hand clickat 600 900; sleep 0.6; }
# Once the whole screen went white and stayed so, also with Listy opened again. This says at which step, and what macOS says about it.
white() {
    screencapture -x "$WORK/w.png" && sips -z 4 4 -s format bmp "$WORK/w.png" --out "$WORK/w.bmp" > /dev/null 2>&1 || return 1
    [ -z "$(tail -c 40 "$WORK/w.bmp" | xxd -p | tr -d 'f\n')" ]
}
asked=""
watch() {
    [ -z "$asked" ] && white || return 0
    asked=1; echo "WHITE after: $1"
    echo "##[group]what macOS says"
    ps -Ao pid,pcpu,rss,etime,comm | grep -E "WindowServer|Listy|Dock|WindowManager|screencapture" | grep -v grep
    ls -lt /Library/Logs/DiagnosticReports "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | head -12
    /usr/bin/log show --last 90s --style compact --predicate 'process == "WindowServer" OR (process == "Listy" AND messageType >= 16)' 2>/dev/null | grep -v "^Timestamp" | cut -c1-260 | tail -150
    echo "##[endgroup]"
    sleep 15; white && echo "WHITE still, after 15 s" || echo "NOT WHITE any more, after 15 s"
    kill -STOP "$PID"; sleep 2; white && echo "WHITE with Listy paused"; kill -CONT "$PID"
}
