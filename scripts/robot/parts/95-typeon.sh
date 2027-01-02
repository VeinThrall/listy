# You're writing in another app, do something on your desktop's paper, and write on without a click: no word may be lost.
. "$HERE/desk.sh"
n="Listy note: Buy index cards"; r="Listy rail"
desk --demo-desk --demo-desk-view both --demo-printer
open -a TextEdit --args -ApplePersistenceIgnoreState YES; sleep 3
hand --app TextEdit key cmd+n; sleep 2; hand click --app TextEdit --role textarea "~"; sleep 0.5; hand type "start"; sleep 1
page() { hand --app TextEdit names --role textarea "~tart" | head -1; }
# writes WHAT WORD: after doing that, this word is on the page too.
writes() { sleep 1.2; hand type " $2"; sleep 0.8; try U11 "$1, and you write on" has "$(page)" "$2"; case "$(page)" in *"$2"*) ;; *) hand click --app TextEdit --role textarea "~tart"; hand key cmd+down; sleep 0.5 ;; esac; }
shot typeon
# (Without a page that takes what's typed, nothing below says anything about Listy.)
try U11 "the page takes what you type" has "$(page)" "tart" || { echo "TextEdit: $(hand --app TextEdit tree | head -8)"; pkill -x TextEdit; return 0 2>/dev/null || exit 0; }
writes "nothing done" zero
try U11 "a tick on the rail" hand click --in "$r" --by "~Business Case Analysis, due" --role button "Done"; writes "a tick on the rail" one
try U11 "Undo" hand click --in "Listy: Undo" --role button "~Undo"; writes "Undo" two
try U11 "a note carried" hand drag --in "$n" "Buy index cards" 30 300 0.5; writes "a note carried" three
try U11 "a day for a note" on "$n" "Buy index cards" "Due…"; there "Save"; sleep 0.6; hand key return; writes "a day for a note" four
try U11 "a note done" hand click --in "$n" "Done"; sleep 2; writes "a note done" five
# And while you write on the paper itself, the keyboard stays there.
n="Listy note: Print NSTP waiver"
try U11 "a note to write on" hand click --in "$n" "Print NSTP waiver"; sleep 2.5; hand type " and bring it"; sleep 2; hand type " on Monday"; sleep 1; shot typeon-note
hand click --app TextEdit --role textarea "~tart"; sleep 1
try U11 "all of that is on the note" there "~and bring it on Monday"
grep -E "keyboard back|look:" "$EVENTS" | cut -c1-600; echo "the page says: $(page)"; pkill -x TextEdit
try U11 "Listy keeps running" alive
