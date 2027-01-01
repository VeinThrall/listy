# What changes around Listy while it's open: the calendars' permission, the internet, its settings' file and its folder.
. "$HERE/real.sh"
connections() { hand menu Go Connections; sleep 1.2; }
away() { open -a Finder; sleep 1.5; open "$REAL"; sleep 2.5; }
make_real; wipe; calendars make; answer "$ID" yes
real; paste_invite "$(invite 30)"; there "Skip the setup"; hand press "Skip the setup"; sleep 1.5
connections
[ "$(setting appleEnabled)" = true ] || hand press --role checkbox "Show calendar events"
sleep 1; hand key cmd+3; sleep 1
try 122 "an event shows" there "~Dentist robots" 8
new_task "Robot homework tomorrow 5pm"

# (Apps hear of a change from macOS. One written into its file is only heard of after this.)
told() { notifyutil -p com.apple.tcc.access.changed; notifyutil -p com.apple.TCC.access.changed; sleep 1; }
answer "$ID" no; told; away
connections; shot changes-refused
try 122 "taken back while it's open, it says so" there "~allowed" 8
hand key cmd+1; sleep 1; shot changes-refused-today
try 122 "your own task is still there" there "~Robot homework"
answer "$ID" yes; told; away
hand key cmd+3; sleep 1
try 122 "given again, the events are back" there "~Dentist robots" 12
echo "macOS's own way of taking it back:"; tccutil reset Calendar "$ID"; away
hand key cmd+1; sleep 1; shot changes-ask
try 122 "asked anew, it keeps running" alive
answer "$ID" yes; told; away
hand key cmd+3; sleep 1
try 122 "and the events come back after that" there "~Dentist robots" 12

# The internet goes while it's open, and comes back.
offline; away
try 138 "without the internet it stays open" there "~Dentist robots"
new_task "Robot offline task tomorrow 6pm"
try 138 "and saves" kept_task "Robot offline task"
online

# Its folder goes while it's open.
mv "$DATA" "$WORK/taken"
new_task "Robot new folder tomorrow 7pm"
try 142 "its folder gone, the next task makes a new one" kept_task "Robot new folder"
try 142 "with what was on the list" kept_task "Robot homework"
offline
