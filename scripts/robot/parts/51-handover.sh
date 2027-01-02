# ⌃⌥Space right after Listy's last window is closed: macOS only then puts the app behind it in front, and the quick bar stays.
for wait in 0 0.3 0.6 1 0 0.3; do
    start --demo-page today --demo-desk --demo-desk-view both
    hand key cmd+w; sleep "$wait"
    hand key ctrl+alt+space; sleep 3
    try 104 "the quick bar stays, ${wait} s after the window was closed" there "Quick bar" 1
    echo "     (Listy says: $(grep peek "$EVENTS" | tail -3 | tr '\n' ' '))"
done
# Going to another app yourself puts it all back.
osascript -e 'tell application "Finder" to activate' > /dev/null; sleep 1
open -a TextEdit --args -ApplePersistenceIgnoreState YES; sleep 3
try 104 "another app in front puts it back" gone "Quick bar" 3
echo "     (Listy says: $(grep peek "$EVENTS" | tail -3 | tr '\n' ' '))"
pkill -x TextEdit
