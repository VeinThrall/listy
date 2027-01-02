# Opened from the .dmg, then from Applications while that's still open, and replaced while it's open.
. "$HERE/real.sh"
fresh
new_task "Robot homework tomorrow 5pm"; kept_task "Robot homework"; quit
mkdir "$WORK/disk"; cp -R "$REAL" "$WORK/disk/"; hdiutil create -quiet -srcfolder "$WORK/disk" -volname "Listy disk" -format UDZO "$WORK/listy.dmg"
hdiutil attach -quiet -nobrowse "$WORK/listy.dmg"; ls "/Volumes/Listy disk"
run() { open --env DYLD_INSERT_LIBRARIES="$WORK/noicons.dylib" "$1" --args -ApplePersistenceIgnoreState YES; sleep 5; }
run "/Volumes/Listy disk/Listy.app"; PID="$(pgrep -n -x Listy)"
try 1 "it opens from the disk" alive
try 1 "with your tasks" there "~Robot homework"
shot from-disk
run "$REAL"; echo "running:"; pgrep -lf "Listy.app/Contents/MacOS"
PID="$(pgrep -n -x Listy)"; shot two-copies
try 1 "opened from Applications too, only one of them runs" is "$(pgrep -lf "Listy.app/Contents/MacOS" | wc -l | tr -d " ")" 1
new_task "Robot with two open tomorrow 6pm"
try 1 "and what you add is kept" kept_task "Robot with two open"
try 1 "beside the rest" kept_task "Robot homework"
pkill -x Listy; sleep 2; PID=""; hdiutil detach -quiet "/Volumes/Listy disk" -force

# A newer one dragged over it, without quitting it first.
real
cp -R "$REAL" "$WORK/newer.app"; plutil -replace CFBundleVersion -string 998 "$WORK/newer.app/Contents/Info.plist"
codesign --force --entitlements Support/Release.entitlements --sign - "$WORK/newer.app" 2>/dev/null
rm -rf "$REAL"; sleep 1
try 7 "its app gone to the Trash, it goes on" alive
new_task "Robot without its app tomorrow 7pm"
try 7 "and saves" kept_task "Robot without its app"
for p in 1 2 3 4 5; do hand key "cmd+$p"; sleep 1; done; hand key cmd+,; sleep 1.5; shot without-app
try 7 "every page opens" alive
hand key cmd+w; mv "$WORK/newer.app" "$REAL"
new_task "Robot during the update tomorrow 8pm"
try 7 "replaced while it's open, it goes on" kept_task "Robot during the update"
quit; real; shot after-update
try 7 "and the newer one opens with everything" there "~Robot during the update"
quit; sign_real
offline
