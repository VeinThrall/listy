# The update notice, when the internet does odd things: nonsense, an error, no answer at all, and days without it.
. "$HERE/real.sh"
fresh
new_task "Robot homework tomorrow 5pm"; kept_task "Robot homework"
cp "$NOTICE/status.json" "$WORK/good.json"
opens() { quit; real; try 138 "$1: it opens, and you're in" there "~Robot homework" 12; }
echo "<html>Sign in to this Wi-Fi</html>" > "$NOTICE/status.json"; opens "a hotel's sign-in page instead of the notice"
: > "$NOTICE/status.json"; opens "an empty notice"
head -c 30000000 /dev/zero > "$NOTICE/status.json"; opens "30 MB of nothing"
"$WORK/invite" new "$WORK/key3" > /dev/null; "$WORK/invite" notice "$WORK/key3" 9.9.9 9.9.9 > "$NOTICE/status.json"; opens "a notice somebody else signed"
rm "$NOTICE/status.json"; opens "no notice there"
offline
python3 -c '
import socket, time
s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("127.0.0.1", 8765)); s.listen(9); kept = []
while True: kept.append(s.accept())' & SILENT=$!
sleep 1; opens "a server that never answers"
try 138 "and meanwhile it can be used" new_task "Robot essay tomorrow 6pm"
try 138 "and saves" kept_task "Robot essay"

# Four days without the internet.
quit; defaults write "$ID" accessChecked -float "$(($(date +%s) - 4 * 86400))"
real; sleep 1; shot days-silent; hand tree | grep -i text | head -5
try 138 "after four days nothing of yours shows while it's checking" gone "~Robot homework" 2
kill "$SILENT"; wait "$SILENT" 2>/dev/null
quit; real; sleep 3; shot days-offline
try 138 "without the internet it says to connect" there "Connect to the internet" 25
hand press "Try again"; sleep 2
try 138 "Try again, still without: it still says so" there "Connect to the internet"
try 138 "your task is kept" kept_task "Robot homework"
cp "$WORK/good.json" "$NOTICE/status.json"; online
try 138 "back online, Try again" hand press "Try again"
try 138 "and you're in" there "~Robot homework" 10
quit; offline; defaults write "$ID" accessChecked -float "$(($(date +%s) - 4 * 86400))"; real
try 138 "without the internet again" there "Connect to the internet" 25
online
try 138 "back online, it opens by itself within a minute" there "~Robot homework" 75

# The invite, as it comes out of a message.
quit; defaults delete "$ID" testerCode; real; there "Your invite"
i="$(invite 30)"
try 2 "an invite in the middle of a message, broken over lines" paste_invite "Hi! Here's your invite:
> ${i:0:60}
> ${i:60:70}
> ${i:130}
See you, Robot."
shot quoted; sleep 1
there "~Robot homework" 4 || echo "(a quoted one isn't taken)"
quit; defaults delete "$ID" testerCode 2>/dev/null; real
paste_invite "Hi! Here's your invite: ${i:0:60}
${i:60:70}
${i:130} See you."
try 2 "one broken over lines opens it" there "~Robot homework" 6
offline
