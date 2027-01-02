# You're writing in another app, do something on your desktop's paper, and write on without a click: no word may be lost.
. "$HERE/desk.sh"
page() { hand --app TextEdit names --role textarea "~tart" | head -1; }
# write: a page in TextEdit, with the keyboard in it. (Its first page often isn't ready for what's typed yet.)
write() {
    pkill -x TextEdit && sleep 1
    open -a TextEdit --args -ApplePersistenceIgnoreState YES; sleep 3
    for _ in 1 2 3 4; do
        hand --app TextEdit key cmd+n; sleep 2; hand clickat 500 400; sleep 0.4; hand type "start"; sleep 0.8
        case "$(page)" in *tart*) back; return 0 ;; esac
    done
    echo "no page in TextEdit takes what's typed" >&2; return 1
}
back() { hand click --app TextEdit --role textarea "~tart"; sleep 0.4; hand key cmd+down; sleep 0.4; }
# writes WHAT WORD: after doing that, this word is on the page too.
writes() {
    sleep 1.2; hand type " $2"; sleep 0.8; try U11 "$1, and you write on" has "$(page)" "$2"
    case "$(page)" in *"$2"*) ;; *) tail -4 "$EVENTS"; back ;; esac
}
desk --demo-desk --demo-desk-view both --demo-printer
n="Listy note: Buy index cards"
# (Without a page that takes what's typed, nothing below says anything about Listy.)
try U11 "a page to write on" write; shot "typeon"
case "$(page)" in *tart*) ;; *) pkill -x TextEdit; return ;; esac
writes "nothing done" zero
try U11 "a tick on the rail" hand click --in "Listy rail" --by "~Business Case Analysis, due" --role button "Done"; writes "a tick on the rail" one
try U11 "Undo" hand click --in "Listy: Undo" --role button "~Undo"; writes "Undo" two
try U11 "a note carried" hand drag --in "$n" "Buy index cards" 30 300 0.5; writes "a note carried" three
try U11 "a day for a note" on "$n" "Buy index cards" "Due…"; there "Save"; sleep 0.6; hand key return; writes "a day for a note" four
try U11 "a note done" hand click --in "$n" "Done"; sleep 2; writes "a note done" five
# And while you write on the paper itself, the keyboard stays there.
n="Listy note: Print NSTP waiver"
try U11 "a note to write on" hand click --in "$n" "Print NSTP waiver"; sleep 2.5; hand type " and bring it"; sleep 2; hand type " on Monday"; sleep 1; shot "typeon-note"
hand click --app TextEdit --role textarea "~tart"; sleep 1
try U11 "all of that is on the note" there "~and bring it on Monday"
echo "the page says: $(page)"; pkill -x TextEdit
grep "keyboard back" "$EVENTS"
try U11 "Listy keeps running" alive
# The same with Listy's own window open behind your page. (It lies over the rail and most notes: this one is beside it.)
others; start --demo-page today --demo-desk --demo-desk-view both; sleep 2
n="Listy note: Email Ms. Reyes"; w="window open: "
try U11 "${w}a page to write on" write; shot typeon-window
case "$(page)" in *tart*)
    writes "${w}nothing done" zero
    try U11 "${w}a note carried" hand drag --in "$n" "Email Ms. Reyes" -10 300 0.5; writes "${w}a note carried" one
    try U11 "${w}a day for a note" on "$n" "Email Ms. Reyes" "Due…"; there "Save"; sleep 0.6; hand key return; writes "${w}a day for a note" two
    try U11 "${w}a note done" hand click --in "$n" "Done"; writes "${w}a note done" three
    try U11 "${w}Undo" hand click --in "Listy: Undo" --role button "~Undo"; writes "${w}Undo" four
    shot typeon-window-end
    echo "the page says: $(page)"; grep "keyboard back" "$EVENTS"
;; esac
pkill -x TextEdit
try U11 "${w}Listy keeps running" alive
