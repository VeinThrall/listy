# The desktop's paper is in windows you can see through, and macOS sends a click there on to whatever lies below, unless something
# is drawn at that very place. So: whatever can be clicked gets its click, also when you haven't pointed at it yet.
. "$HERE/desk.sh"
r="Listy rail"
# holes WHAT: nothing in Listy's paper lets a click through. (The pointer rests where there's nothing.)
holes() {
    hand hoverat 600 1000; sleep 0.6
    hand holes "~, due" > "$WORK/holes.txt" 2> "$WORK/looked.txt"
    try L10 "$1 ($(cat "$WORK/looked.txt")): every click counts" is "$(grep -c . "$WORK/holes.txt")" 0
    head -12 "$WORK/holes.txt"
}
for look in kitchen board whites cafe tiles pastry evening; do
    desk --demo-desk --demo-desk-view rail --demo-rail-look "$look" --demo-spike 3 --demo-printer
    holes "$look, the rail"
    [ "$look" = kitchen ] || [ "$look" = cafe ] || continue
    try L10 "$look: a task's card" menu "Business Case Analysis" "Details"; sleep 1
    holes "$look, a task's card"
    hand key esc; sleep 0.6
    hand click --in "$r" --by "~Business Case Analysis, due" --role button "Done"; sleep 1.6
    holes "$look, the Undo slip"
    hand key ctrl+alt+space; sleep 1.2
    holes "$look, the quick bar"
    hand key esc; sleep 0.6
done
desk --demo-desk --demo-desk-view notes --demo-notes-style each
holes "sticky notes"
desk --demo-desk --demo-desk-view notes --demo-notes-style list
holes "one list"
