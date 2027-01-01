# Taking Listy off a Mac with "Uninstall Listy.command", with Listy open and in use.
. "$HERE/real.sh"
fresh
new_task "Robot leftover fri 3pm"; kept_task "Robot leftover"
settings_page Privacy; mkdir -p "$HOME/Documents/Listy Prep"; echo x > "$HOME/Documents/Listy Prep/mine.md"
tile() { defaults write com.apple.dock persistent-apps -array-add "<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>file://$1/</string><key>_CFURLStringType</key><integer>15</integer></dict></dict></dict>"; }
tile /System/Applications/Chess.app; tile /Applications/Listy.app; tile /System/Applications/Clock.app; killall Dock; sleep 3
tiles() { defaults read com.apple.dock persistent-apps | grep _CFURLString\" ; }
disk() { /usr/libexec/PlistBuddy -c "Print :persistent-apps" "$HOME/Library/Preferences/com.apple.dock.plist" 2>/dev/null | grep "_CFURLString = "; }
dock() { echo "DOCK $1, as macOS says ($(tiles | wc -l | tr -d ' ')):"; tiles | sed 's/^ */DOCK   m /'; echo "DOCK $1, in the file ($(disk | wc -l | tr -d ' ')):"; disk | sed 's/^ */DOCK   f /'; }
dock before
before="$(tiles | wc -l)"; ln -sfn /Applications/Listy.app "$HOME/Desktop/Listy"
echo "Cancel first"; LISTY_ANSWER_REMOVE=Cancel bash "$HERE/uninstall-candidate.command"
try 0 "Cancel leaves everything" test -d "$REAL" -a -d "$DATA"
said="$(LISTY_ANSWER_REMOVE=Remove bash "$HERE/uninstall-candidate.command" 2>&1)"; echo "$said"; sleep 3
dock after
try 0 "Listy is closed" test -z "$(pgrep -x Listy)"
try 0 "the app is gone" test ! -e "$REAL"
try 0 "what it saved is gone" test ! -e "$DATA"
try 0 "its settings are gone" test -z "$(defaults read "$ID" 2>/dev/null)"
try 0 "the Desktop's shortcut is gone" test ! -L "$HOME/Desktop/Listy"
try 0 "its Dock tile is gone" hasnt "$(tiles)" "Listy.app"
try 0 "the other tiles aren't" test "$(tiles | wc -l)" -eq $((before - 1))
try 0 "it says the prep sheets are still there" has "$said" "Listy Prep"
try 0 "and they are" test -s "$HOME/Documents/Listy Prep/mine.md"
sleep 8; dock "a while after"
echo "what still says Listy:"; find "$HOME/Library" "$HOME/Documents" "$HOME/Desktop" /Applications -iname '*listy*' -not -path '*/work/*' 2>/dev/null | head -30
echo "the list of what opens at login:"; soon 20 sudo sfltool dumpbtm 2>/dev/null | grep -i -B3 -A8 "listy" | head -30
offline
# Put back, as if installed again: it starts like new.
cp -R "$APP" "$WORK/again.app"; rm -f "$KEY"; fresh; shot installed-again
try 0 "installed again, it starts empty" gone "~Robot leftover" 3
offline
