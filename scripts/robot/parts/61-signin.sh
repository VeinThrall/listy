# The real app, from the first opening: invites, signing out, updating, and what's kept.
. "$HERE/real.sh"
wrong() { paste_invite "$1"; there "~$2" 3; }

try 1 "Listy is in Applications" make_real
wipe
try 1 "and it opens" real
try 2 "it asks for an invite" there "Your invite"
hand press "Copy this Mac's ID"; sleep 0.5
mac="$(pbpaste)"
try 4 "this Mac's ID is on the clipboard ($mac)" test -n "$mac"
try 3 "nonsense" wrong "hello there" "$(grep -A1 'case .notACode' Sources/Listy/Access.swift Sources/ListyAccess/*.swift | grep -oE '"[^"]{12,}"' | head -1 | tr -d '"' | cut -c1-20)"
shot signin-wrong
"$WORK/invite" new "$WORK/key2" >/dev/null
try 3 "an invite somebody else made" wrong "$("$WORK/invite" make "$WORK/key2" "$RELEASE" 30)" "isn't valid"
try 3 "one that has ended" wrong "$(invite -1)" "has ended"
try 3 "one for another Mac" wrong "$(invite 30 MAC-AAAA-BBBB-CCCC-DDDD)" "for another Mac"
old="$("$WORK/invite" make "$KEY" 0.9.0 30)"
paste_invite "$old"; sleep 0.8
try 3 "one for an old Listy doesn't open it" there "Your invite"
hand tree | grep -i text | head -12
try 2 "a right one" paste_invite "$(invite 30 "$mac")"
try 2 "and you're in: the setup is there" there "Skip the setup"
hand press "Skip the setup"; sleep 1.5
try 13 "skipping the setup opens Listy" there "Pages"

try 141 "a task is added" new_task "Robot homework tomorrow 5pm"
try 141 "it's there" there "~Robot homework"
force_quit
try 141 "Listy opens after being stopped" real
try 141 "the task is still there" there "~Robot homework"
try 13 "and the setup doesn't come back" gone "Skip the setup" 2

offline; quit
try 138 "with the internet off it opens" real
try 138 "and you're in" there "~Robot homework"
online

hand key cmd+,; sleep 1.5
hand press "Privacy"; sleep 1
shot real-privacy
try 6 "Sign out" hand press --role button "Sign out"
sleep 1; shot signout; hand tree | grep -n "Sign out\|Cancel"
try 6 "it asks first" there "~Sign out of Listy on this Mac"
try 6 "Cancel" hand press --role button "Cancel"
sleep 0.8
try 6 "keeps you in" there "~Robot homework"
hand press --role button "Sign out"; sleep 1
try 6 "Sign out, in the question" hand press --by "~Sign out of Listy on this Mac" --role button "Sign out"
sleep 1.5; shot signed-out
try 6 "nobody's in" there "Your invite"
try 6 "your tasks are still on the Mac" kept_task "Robot homework"
try 6 "nothing of yours is on the desktop" gone "~Robot homework" 2
paste_invite "$(invite 30)"; sleep 2
try 6 "back in, the task is there" there "~Robot homework"

# A newer build over this one.
quit
plutil -replace CFBundleVersion -string 999 "$REAL/Contents/Info.plist"
codesign --force --options runtime --entitlements Support/Release.entitlements --sign - "$REAL" 2>/dev/null
try 7 "a newer Listy over it opens" real
try 7 "with your tasks, and no invite asked" there "~Robot homework"

# The other pages, from the update notice.
notice 9.9.9; quit; real; sleep 2; shot too-old
try 7 "one that's no longer allowed says there's a new one" there "There's a new Listy"
try 7 "and shows none of your tasks" gone "~Robot homework" 2
sleep 1; notice; quit; real; sleep 2
try 7 "it opens again when it's allowed again" there "~Robot homework"
sleep 1; notice "" ROBOT2; quit; real; sleep 2; shot switched-off
try 3 "an invite that's switched off says so" there "~switched off"
sleep 1; notice; quit; real; sleep 2
quit; defaults write "$ID" testerCode -string "$(invite -1)"
real; shot ended
try 143 "an invite that has ended says so" there "~has ended"
try 143 "and shows none of your tasks" gone "~Robot homework" 2
try 143 "your data is kept" kept_task "Robot homework"
try 143 "a new one" paste_invite "$(invite 30)"
try 143 "brings it all back" there "~Robot homework"

# The first look at the notice takes long (a hotel's network): you can still get in.
wipe; offline
python3 -c '
import socket, time
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("127.0.0.1", 8765)); s.listen(5); time.sleep(120)' &
SERVER=$!
sleep 1; real
try 2 "with a network that never answers, an invite" paste_invite "$(invite 30)"
try 2 "still opens Listy" there "Skip the setup" 3
offline
