# Listy without its icon in the Dock, and without "Keep running in the menu bar". Each time: does Listy keep the keyboard, like an app you've
# just clicked in? (macOS puts an app in the background when its icon goes.)
. "$HERE/desk.sh"
kind() { lsappinfo info -only ApplicationType "$PID" 2>/dev/null | grep -oE 'Foreground|UIElement|BackgroundOnly'; }
# turned KIND: it is that, within a few seconds.
turned() { for _ in 1 2 3 4 5 6 7 8 9 10; do [ "$(kind)" = "$1" ] && return 0; sleep 0.3; done; is "$(kind)" "$1"; }
front() { for _ in 1 2 3 4 5 6 7 8 9 10; do [ "$(hand front)" = Listy ] && return 0; sleep 0.3; done; is "$(hand front)" Listy; }
flip() { hand "$1" --role checkbox --by "$2" "0|1"; }
settings() { hand key "cmd+,"; sleep 1.5; hand click --role button General; sleep 1; }
for how in click press; do
    say "with a $how"
    start --demo-page today --demo-desk --demo-desk-view rail
    try 116 "in front at first" front
    try 116 "with an icon in the Dock" turned Foreground
    hand key cmd+w; sleep 1.5
    try 116 "its window closed, it's gone" away Today
    try 116 "and the icon too" turned UIElement
    hand status; sleep 1.2
    try 116 "the menu bar opens it" hand "$how" "Open Listy"
    try 116 "its window is back" up Today
    try 116 "and in front" front
    try 116 "with its icon" turned Foreground
    settings; try 116 "Settings is open, with the keys" up General
    try 116 "Never in the Dock" flip "$how" "Never in the Dock"
    try 116 "the icon goes" turned UIElement
    sleep 0.6; try 116 "Listy is still in front" front
    shot "dock-never-$how"
    hand key cmd+w; sleep 1
    try 116 "⌘W closes Settings" away General
    hand key cmd+w; sleep 1.5
    try 116 "and then the window" away Today
    try 116 "without a window it keeps running" alive
    hand status; sleep 1.2
    try 116 "the menu bar opens it, without an icon" hand "$how" "Open Listy"
    try 116 "its window is back again" up Today
    try 116 "in front" front
    try 116 "still without an icon" turned UIElement
    settings; try 116 "Settings once more" up General
    try 116 "the icon is allowed again" flip "$how" "Never in the Dock"
    try 116 "and there" turned Foreground
    sleep 0.6; try 116 "Listy is in front" front
    try 116 "Keep running in the menu bar, off" flip "$how" "Keep running in the menu bar"; sleep 1
    shot "dock-quits-$how"; was="$PID"
    hand key cmd+w; sleep 1; hand key cmd+w; sleep 3
    try 116 "then closing the last window quits it" bash -c "! kill -0 $was 2>/dev/null"
    PID=""; pkill -x Listy; sleep 1
done
