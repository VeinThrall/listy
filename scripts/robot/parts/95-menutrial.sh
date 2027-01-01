# A trial, not a check: what closes the menu inside a right-click menu of SwiftUI's while it's open.
quit
xcrun swiftc -O -o "$WORK/menus" scripts/robot/trial/menus.swift 2>&1 | grep -E 'error' | head -20
high="$(hand windows > /dev/null 2>&1; osascript -e 'tell application "Finder" to get item 4 of (get bounds of window of desktop)' 2>/dev/null)"; high="${high:-1080}"
trial() {
    "$WORK/menus" "$@" & local it=$!
    sleep 1.5
    # (Its window is 260 by 170, from 300,400 counted from the bottom.)
    hand --app menus rightat 430 $((high - 400 - 110)); sleep 0.7
    hand --app menus --pause "${hold:-6}" choose "Desktop" "Item 2"; sleep 0.8
    kill $it 2>/dev/null; wait $it 2>/dev/null
}
for i in 3 0 1 2 5 6 7 8 10 11 12 13; do trial "$i"; done
for i in 5 14 6 11; do trial "$i" copy; done
try T1 "the trial ran" true
