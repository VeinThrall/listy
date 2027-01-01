# A damaged file: Listy says so, and never writes over it with nothing.
. "$HERE/real.sh"
fresh
new_task "Robot homework tomorrow 5pm"
kept_task "Robot homework"
quit; find "$DATA" -type f
f="$(grep -rl "Robot homework" "$DATA" | head -1)"
head -c 40 "$f" > "$WORK/half"; cp "$WORK/half" "$f"
try 142 "Listy opens" real
shot damaged
try 142 "it says so" there "~couldn't read"
new_task "Second homework tomorrow 6pm"
quit; find "$DATA" -type f
try 142 "and keeps the damaged file" bash -c "find '$DATA' -type f -exec cmp -s {} '$WORK/half' \\; -print | grep ."
real
try 142 "the new task is kept" there "~Second homework"
quit
# One that can't be opened at all.
f="$(grep -rl "Second homework" "$DATA" | head -1)"; chmod 000 "$f"
real; hand key cmd+1; sleep 1; shot unreadable
try 142 "and not that there's nothing yet" gone "Nothing here yet" 2
try 142 "a file it may not read: it says so" there "~couldn't read"
new_task "Third homework tomorrow 7pm"; quit
chmod 600 "$DATA"/*; find "$DATA" -type f
try 142 "and what was in it is still there" kept_task "Second homework"
offline
