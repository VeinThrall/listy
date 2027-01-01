# (For finding out only.) Does taking a tile out of the Dock's list work while its app is still there, and how soon?
tile() { defaults write com.apple.dock persistent-apps -array-add "<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>file://$1/</string><key>_CFURLStringType</key><integer>15</integer></dict></dict></dict>"; }
tiles() { defaults read com.apple.dock persistent-apps | grep _CFURLString\" ; }
has() { tiles | grep -c "$1"; }
gone_after() { local i; for i in $(seq 0 25); do [ "$(has "$1")" = 0 ] && { echo "DOCKTILE $2: $1 gone after $i s"; return 0; }; sleep 1; done; echo "DOCKTILE $2: $1 still there after 25 s"; }
out_of() { # out_of FILE APP: deletes that app's tile in that file.
    local n i url
    n="$(/usr/libexec/PlistBuddy -c "Print :persistent-apps" "$1" 2>/dev/null | grep -a -c "tile-data" || true)"
    for ((i = n - 1; i >= 0; i--)); do
        url="$(/usr/libexec/PlistBuddy -c "Print :persistent-apps:$i:tile-data:file-data:_CFURLString" "$1" 2>/dev/null || true)"
        case "$url" in */"$2"/*) /usr/libexec/PlistBuddy -c "Delete :persistent-apps:$i" "$1" >/dev/null 2>&1; echo "DOCKTILE deleted entry $i of $n in the copy" ;; esac
    done
}
sw_vers | tail -2
tile /System/Applications/Chess.app; tile /System/Applications/Stickies.app; killall Dock; sleep 8
echo "DOCKTILE start: $(tiles | grep -c .) tiles, Chess $(has Chess.app), Stickies $(has Stickies.app)"
# The new way: ask macOS, give it back.
list="$(mktemp -d)/dock.plist"
defaults export com.apple.dock "$list"; echo "DOCKTILE export said $?, $(wc -c < "$list" | tr -d ' ') bytes"
out_of "$list" Chess.app
defaults import com.apple.dock "$list"; echo "DOCKTILE import said $?"
echo "DOCKTILE right after the import: Chess $(has Chess.app), tiles $(tiles | grep -c .)"
killall Dock; echo "DOCKTILE right after the Dock was stopped: Chess $(has Chess.app)"
gone_after Chess.app "new way"
sleep 6; echo "DOCKTILE new way, later: Chess $(has Chess.app), Stickies $(has Stickies.app), tiles $(tiles | grep -c .)"
# The old way: the file on the disk, then macOS's settings service and the Dock are stopped.
out_of "$HOME/Library/Preferences/com.apple.dock.plist" Stickies.app
echo "DOCKTILE old way, right after the file changed: Stickies $(has Stickies.app)"
killall cfprefsd; killall Dock; echo "DOCKTILE old way, right after both were stopped: Stickies $(has Stickies.app)"
gone_after Stickies.app "old way"
sleep 6; echo "DOCKTILE old way, later: Chess $(has Chess.app), Stickies $(has Stickies.app), tiles $(tiles | grep -c .)"
