# Finding out (not to join): where macOS 27 keeps its answers about calendars, and what its Dock does with a list it's given.
echo "-- answers"; csrutil status; sw_vers -productVersion
ls -laO "$HOME/Library/Application Support/com.apple.TCC" "/Library/Application Support/com.apple.TCC" 2>&1
sudo lsof -c tccd 2>/dev/null | grep -iE "db|sqlite" | head
sudo sqlite3 "/Library/Application Support/com.apple.TCC/TCC.db" ".schema access" "select service,client,auth_value from access where service like '%Calendar%' or client like '%listy%'" 2>&1 | head -30
sudo find /private/var /Library "$HOME/Library" -name "TCC*.db*" 2>/dev/null | head
ps aux | grep -i [t]ccd
echo "-- the Dock"
tile() { defaults write com.apple.dock persistent-apps -array-add "<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>file://$1/</string><key>_CFURLStringType</key><integer>15</integer></dict></dict></dict>"; }
tiles() { defaults read com.apple.dock persistent-apps | grep _CFURLString\" | sed 's/.*= //' | tr '\n' ' '; }
echo "at first: $(tiles)"
cp -R "$APP" /Applications/Listy.app 2>/dev/null
tile /System/Applications/Chess.app; tile /Applications/Listy.app; tile /System/Applications/Clock.app; killall Dock; sleep 4
echo "with ours: $(tiles)"
list="$(mktemp -d)/dock.plist"
take_out() {
    defaults export com.apple.dock "$list"; echo "export: $?"
    n="$(/usr/libexec/PlistBuddy -c "Print :persistent-apps" "$list" | grep -a -c "tile-data")"; echo "n: $n"
    for ((i = n - 1; i >= 0; i--)); do
        url="$(/usr/libexec/PlistBuddy -c "Print :persistent-apps:$i:tile-data:file-data:_CFURLString" "$list" 2>&1)"; echo "$i $url"
        case "$url" in */Listy.app/*) /usr/libexec/PlistBuddy -c "Delete :persistent-apps:$i" "$list"; echo "deleted $i: $?" ;; esac
    done
}
take_out
defaults import com.apple.dock "$list"; echo "import: $?"; echo "right after: $(tiles)"
killall Dock; echo "kill: $?"
for s in 1 2 3 5 10; do sleep "$s"; echo "+$s: $(tiles)"; done
ours() { tiles | grep -q "Listy.app"; }
if ours; then echo "-- again, and the Dock is stopped hard"; take_out; defaults import com.apple.dock "$list"; killall -KILL Dock; for s in 1 3 8; do sleep "$s"; echo "+$s: $(tiles)"; done; fi
if ours; then echo "-- stopped hard before and after"; take_out; killall -KILL Dock; defaults import com.apple.dock "$list"; killall -KILL Dock; for s in 1 3 8; do sleep "$s"; echo "+$s: $(tiles)"; done; fi
if ours; then echo "-- the key alone, emptied first"; take_out; defaults delete com.apple.dock persistent-apps; defaults import com.apple.dock "$list"; echo "right after: $(tiles)"; killall -KILL Dock; for s in 1 3 8; do sleep "$s"; echo "+$s: $(tiles)"; done; fi
echo "-- the question"
. "$HERE/real.sh"
swiftc -O "$HERE/question.swift" -o "$WORK/question"; echo "question: $?"
clang -fobjc-arc -dynamiclib -framework AppKit -framework EventKit "$HERE/asks.m" -o "$WORK/asks.dylib"; echo "asks: $?"
make_real; wipe
open -n --env DYLD_INSERT_LIBRARIES="$WORK/asks.dylib" --env ASKS_TO="$WORK/asked.txt" "$REAL"
sleep 4; shot question-listy; by_hand && question no; sleep 2; cat "$WORK/asked.txt"; pkill -x Listy; offline
