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
calendars make & sleep 9
windows_of_macos | grep -v "^Listy"; 
for who in UserNotificationCenter universalAccessAuthWarn CoreServicesUIAgent tccd "Calendar maker" maker; do pgrep -lx "$who"; osascript -e "tell application \"System Events\" to tell process \"$who\" to get entire contents of windows" 2>&1 | head -c 1500; echo; done
owner="$(windows_of_macos | grep -viE "^(Listy|Dock|Window Server|Control Cent|Finder|Spotlight|SystemUIServer|WindowManager|Wallpaper|Notification)" | head -3)"; echo "maybe: $owner"
shot question-maker
hand --app UserNotificationCenter tree 2>&1 | head -20
osascript -e 'tell application "System Events" to tell process "UserNotificationCenter" to click button "Allow Full Access" of window 1' 2>&1
sleep 2; if windows_of_macos | grep -q "UserNotificationCenter"; then hand --app UserNotificationCenter press "Allow Full Access" 2>&1; sleep 2; windows_of_macos | grep "UserNotificationCenter" && { echo "by place"; hand clickat 960 380 2>&1; }; fi
sleep 3; shot question-pressed; wait; echo "again:"; calendars make; calendars list
make_real; wipe; real; paste_invite "$(invite 30)"; sleep 2
hand press "Allow"; sleep 4; shot question-listy; windows_of_macos | grep -v "^Listy"
osascript -e 'tell application "System Events" to tell process "UserNotificationCenter" to click button "Allow Full Access" of window 1' 2>&1
sleep 3; shot question-listy-after; hand tree | grep -iE "allow|calendar|system" | head
echo "reset:"; tccutil reset Calendar "$ID"; real; hand tree | grep -iE "allow|calendar|system" | head
offline
