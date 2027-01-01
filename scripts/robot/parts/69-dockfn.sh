# (For finding out only.) The installer's own way of taking its tile out of the Dock, with the function as it is in the file.
tile() { defaults write com.apple.dock persistent-apps -array-add "<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>file://$1/</string><key>_CFURLStringType</key><integer>15</integer></dict></dict></dict>"; }
tiles() { defaults read com.apple.dock persistent-apps | grep _CFURLString\" ; }
sw_vers | tail -2
tile /System/Applications/Chess.app; tile /System/Applications/Stickies.app; killall Dock; sleep 8
echo "DOCKFN start: Chess $(tiles | grep -c Chess.app), Stickies $(tiles | grep -c Stickies.app), tiles $(tiles | grep -c .)"
APP_NAME=Chess
eval "$(sed -n '/^remove_from_dock() {/,/^}/p' scripts/installer-header.sh)"
remove_from_dock; echo "DOCKFN the function said $?"
echo "DOCKFN right after: Chess $(tiles | grep -c Chess.app), Stickies $(tiles | grep -c Stickies.app), tiles $(tiles | grep -c .)"
sleep 8; echo "DOCKFN later: Chess $(tiles | grep -c Chess.app), Stickies $(tiles | grep -c Stickies.app), tiles $(tiles | grep -c .)"
try 0 "the installer's way takes the tile out" test "$(tiles | grep -c Chess.app)" = 0
try 0 "and leaves the others" test "$(tiles | grep -c Stickies.app)" = 1
