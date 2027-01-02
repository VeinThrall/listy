# You're writing in another app, do something on your desktop's paper, and write on without a click: no word may be lost.
. "$HERE/desk.sh"
page() { hand --app TextEdit names --role textarea "~tart" | head -1; }
# write: a page in TextEdit, with the keyboard in it.
write() {
    pkill -x TextEdit && sleep 1
    echo "start" > "$WORK/page.txt"; open -a TextEdit "$WORK/page.txt" --args -ApplePersistenceIgnoreState YES
    hand --app TextEdit wait "~tart" 15 --role textarea; back
}
back() { hand click --app TextEdit --role textarea "~tart"; sleep 0.4; hand key cmd+down; sleep 0.4; }
# writes WHAT WORD: after doing that, this word is on the page too.
writes() {
    sleep 1.2; hand type " $2"; sleep 0.8; try U11 "$1, and you write on" has "$(page)" "$2"
    case "$(page)" in *"$2"*) ;; *) grep -aE "keyboard back|look:" "$EVENTS" | tail -4 | cut -c1-500; back ;; esac
}
round() {
    n="Listy note: Buy index cards"
    write; shot "typeon${1:+-window}"
    writes "$1nothing done" zero
    try U11 "$1a tick on the rail" hand click --in "Listy rail" --by "~Business Case Analysis, due" --role button "Done"; writes "$1a tick on the rail" one
    try U11 "$1Undo" hand click --in "Listy: Undo" --role button "~Undo"; writes "$1Undo" two
    try U11 "$1a note carried" hand drag --in "$n" "Buy index cards" 30 300 0.5; writes "$1a note carried" three
    try U11 "$1a day for a note" on "$n" "Buy index cards" "Due…"; there "Save"; sleep 0.6; hand key return; writes "$1a day for a note" four
    try U11 "$1a note done" hand click --in "$n" "Done"; sleep 2; writes "$1a note done" five
    # And while you write on the paper itself, the keyboard stays there.
    n="Listy note: Print NSTP waiver"
    try U11 "$1a note to write on" hand click --in "$n" "Print NSTP waiver"; sleep 2.5; hand type " and bring it"; sleep 2; hand type " on Monday"; sleep 1; shot "typeon-note${1:+-window}"
    hand click --app TextEdit --role textarea "~tart"; sleep 1
    try U11 "$1all of that is on the note" there "~and bring it on Monday"
    echo "the page says: $(page)"; pkill -x TextEdit
    grep -aE "keyboard back|look:" "$EVENTS" | cut -c1-500
    try U11 "$1Listy keeps running" alive
}
desk --demo-desk --demo-desk-view both --demo-printer; round ""
# The same with Listy's own window open behind your page.
others; start --demo-page today --demo-desk --demo-desk-view both; sleep 2; round "window open: "
