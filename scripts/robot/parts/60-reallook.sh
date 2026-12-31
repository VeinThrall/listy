# Only looks: what the real app and macOS show, for writing the parts after it.
. "$HERE/real.sh"
make_real || bad 2 "the test copy"
see() { echo "::group::$1"; hand tree; hand windows; echo "::endgroup::"; shot "$2" 900; }
ask() { echo "::group::macOS: $1"; for a in UserNotificationCenter "Notification Center" NotificationCenter; do echo "-- $a"; hand --app "$a" tree all | head -60; done; echo "::endgroup::"; }
wipe; tccutil reset Calendar 2>&1
sudo sqlite3 "/Library/Application Support/com.apple.TCC/TCC.db" "select service, client, auth_value from access" 2>&1 | head -20
sqlite3 "$HOME/Library/Application Support/com.apple.TCC/TCC.db" "select service, client, auth_value from access" 2>&1 | head -20
real; see "sign in" r-signin
paste_invite "$(invite 30)"; sleep 3; see "after the invite" r-setup
cat "$WORK/server.txt"
ask "first question"
hand press Allow; sleep 3; ask "calendar question"; shot r-ask 900
allow_calendars; sleep 3; see "allowed" r-allowed
calendars make
sqlite3 "$HOME/Library/Application Support/com.apple.TCC/TCC.db" "select service, client, auth_value from access" 2>&1 | grep -i cal
for s in 1 2 3; do hand key return; sleep 2; see "setup step $s" "r-step$s"; done
ask "after setup"
hand key cmd+,; sleep 2
for t in General Look Reminders Stations Privacy; do hand press --role button "$t" || hand click "$t"; sleep 2; see "settings $t" "r-$t"; done
defaults export "$ID" - | head -5; setting onboardingDone; setting loginItemSet; setting appleEnabled
sfltool dumpbtm 2>&1 | grep -i -B12 -A6 "listy" | head -60
open "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"; sleep 6
echo "::group::Login Items"; hand --app "System Settings" tree | head -150; echo "::endgroup::"; shot r-login 900
open "x-apple.systempreferences:com.apple.Notifications-Settings.extension"; sleep 5
echo "::group::Notifications"; hand --app "System Settings" tree | head -150; echo "::endgroup::"; shot r-notices 900
open "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"; sleep 5
echo "::group::Calendars"; hand --app "System Settings" tree | head -150; echo "::endgroup::"; shot r-calendars 900
osascript -e 'quit app "System Settings"'
hand key cmd+w; hand menu File Connections 2>&1; hand menuhas
offline
