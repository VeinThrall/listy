# Taking Listy off a Mac with "Uninstall Listy.command", with Listy open and in use.
. "$HERE/real.sh"
fresh
new_task "Robot leftover fri 3pm"; kept_task "Robot leftover"
settings_page Privacy; mkdir -p "$HOME/Documents/Listy Prep"; echo x > "$HOME/Documents/Listy Prep/mine.md"
tile() { defaults write com.apple.dock persistent-apps -array-add "<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>file://$1/</string><key>_CFURLStringType</key><integer>15</integer></dict></dict></dict>"; }
tile /System/Applications/Chess.app; tile /Applications/Listy.app; tile /System/Applications/Clock.app; killall Dock; sleep 3
tiles() { defaults read com.apple.dock persistent-apps | grep _CFURLString\" ; }
before="$(tiles | wc -l)"; ln -sfn /Applications/Listy.app "$HOME/Desktop/Listy"
echo "Cancel first"; LISTY_ANSWER_REMOVE=Cancel bash "Uninstall Listy.command"
try 0 "Cancel leaves everything" test -d "$REAL" -a -d "$DATA"
echo "DOCKNOW before: Listy tiles $(tiles | grep -c Listy.app), settings file $(ls "$HOME/Library/Preferences/$ID.plist" 2>/dev/null | wc -l | tr -d ' '), settings $(defaults read "$ID" 2>/dev/null | wc -l | tr -d ' ') lines"
said="$(LISTY_ANSWER_REMOVE=Remove bash "Uninstall Listy.command" 2>&1)"; echo "$said"
echo "DOCKNOW right after: Listy tiles $(tiles | grep -c Listy.app), settings file $(ls "$HOME/Library/Preferences/$ID.plist" 2>/dev/null | wc -l | tr -d ' '), settings $(defaults read "$ID" 2>/dev/null | wc -l | tr -d ' ') lines"
# (The Dock starts again and takes a while over its list, longest on macOS 15.)
t0=$(date +%s); for _ in $(seq 1 30); do tiles | grep -q "Listy.app" || break; sleep 1; done; sleep 2
echo "DOCKNOW waited $(( $(date +%s) - t0 )) s"
echo "DOCKNOW after the wait: Listy tiles $(tiles | grep -c Listy.app), settings file $(ls "$HOME/Library/Preferences/$ID.plist" 2>/dev/null | wc -l | tr -d ' '), settings $(defaults read "$ID" 2>/dev/null | wc -l | tr -d ' ') lines"
try 0 "Listy is closed" test -z "$(pgrep -x Listy)"
try 0 "the app is gone" test ! -e "$REAL"
try 0 "what it saved is gone" test ! -e "$DATA"
try 0 "its settings are gone" test -z "$(defaults read "$ID" 2>/dev/null)"
try 0 "and so is their file" test ! -e "$HOME/Library/Preferences/$ID.plist"
try 0 "the Desktop's shortcut is gone" test ! -L "$HOME/Desktop/Listy"
try 0 "its Dock tile is gone" hasnt "$(tiles)" "Listy.app"
try 0 "the other tiles aren't" test "$(tiles | wc -l)" -eq $((before - 1))
try 0 "it says the prep sheets are still there" has "$said" "Listy Prep"
try 0 "and they are" test -s "$HOME/Documents/Listy Prep/mine.md"
echo "what still says Listy:"; find "$HOME/Library" "$HOME/Documents" "$HOME/Desktop" /Applications -iname '*listy*' -not -path '*/work/*' 2>/dev/null | head -30
echo "the list of what opens at login:"; soon 20 sudo sfltool dumpbtm 2>/dev/null | grep -i -B3 -A8 "listy" | head -30
offline
# Put back, as if installed again: it starts like new.
cp -R "$APP" "$WORK/again.app"; rm -f "$KEY"; fresh; shot installed-again
try 0 "installed again, it starts empty" gone "~Robot leftover" 3
offline
