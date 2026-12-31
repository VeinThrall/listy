# Only looks: what's on every screen, the way the hand sees it. (For writing the other parts.)
csrutil status; sw_vers; system_profiler SPDisplaysDataType 2>/dev/null | grep -i resol
sudo sqlite3 "/Library/Application Support/com.apple.TCC/TCC.db" "select service, client, auth_value from access" 2>&1 | head -40
seen() { echo "::group::$1"; hand tree; hand windows; echo "::endgroup::"; }
look() { local name="$1"; shift; start "$@" && seen "$name"; }
for page in today orders calendar prep report connections; do look "page $page" --demo-page "$page"; done
hand menuhas
shot look-connections
look "tasks notes" --demo-page orders --demo-tasks-view notes
look "tasks list" --demo-page orders --demo-tasks-view notes --demo-notes-style list
look "new task" --demo-page today --demo-newtask --demo-more
look "details" --demo-page orders --demo-details
look "timer" --demo-page today --demo-cook
for step in connect look ready; do look "setup $step" --demo-page today --demo-onboarding "$step"; done
look "sign in" --demo-page today --demo-sign-in tester
look "settings" --demo-page today --demo-settings general
look "desk" --demo-page today --demo-desk --demo-desk-view both --demo-printer --demo-desk-only
shot look-desk
look "desk list" --demo-page today --demo-desk --demo-notes-style list --demo-desk-only
look "peek" --demo-page today --demo-desk-only --demo-peek
look "tab" --demo-page today --demo-desk-only --demo-peek-tab
look "card" --demo-page today --demo-desk-only --demo-card quiz
start --demo-page today
hand status; sleep 2; seen "menu bar"; shot look-menubar
hand key esc
# Whether clicks and keys get through.
hand key cmd+n; sleep 2; hand type "Robot essay friday 5pm"; sleep 1; seen "typed"; shot look-typed
