# Full screen, first with an app of macOS's own, then with Listy: does the window get there, what do the keys do, and does it come back.
# (Without the first one, a stuck screen here says nothing about Listy.)
# big APP: its window is as large as the screen and has something in it. look APP WHAT: its windows over the next half minute.
big() { hand --app "$1" tree | grep -m1 -qE 'Window/StandardWindow -?[0-9]+,[0-9]+ 1920x(9[0-9][0-9]|10[0-9][0-9]) '; }
look() {
    local from=$SECONDS got=no
    while [ $((SECONDS - from)) -lt 30 ]; do
        if big "$1"; then got="after $((SECONDS - from)) s"; break; fi
        echo "   $((SECONDS - from)) s: $(hand --app "$1" windows | awk '$1 == 0' | tr '\n' ';') $(hand --app "$1" tree | grep '^Window/' | grep -v 'Listy tab' | tr '\n' ';')"
        sleep 3
    done
    echo "   $2 fills the screen: ${got}"; [ "$got" != no ]
}
echo "text" > "$WORK/some.txt"; open -a TextEdit "$WORK/some.txt"; sleep 4
hand --app TextEdit menu View "Enter Full Screen" || hand key ctrl+cmd+f
if look TextEdit TextEdit; then others=yes; else others=no; fi
shot fullscreen-textedit; pkill -x TextEdit; sleep 5
for page in orders calendar; do
    start --demo-page "$page"
    hand menu View "Enter Full Screen" || hand key ctrl+cmd+f
    (sleep 2; sample "$PID" 3 -mayDie -file "$WORK/full-$page.txt" > /dev/null 2>&1) &
    if look Listy "Listy ($page)"; then
        try 50 "Listy fills the screen ($page)" true
        shot "fullscreen-${page}"
        hand key cmd+n; sleep 1.5; try 26 "a new task there ($page)" there "What do you need to do?"
        hand key esc; sleep 2; try 26 "Esc closes only that ($page)" gone "What do you need to do?"
        try 26 "and Listy still fills the screen ($page)" big Listy
        hand menu View "Exit Full Screen" || hand key ctrl+cmd+f
        sleep 5; try 50 "and its window comes back ($page)" bash -c "! '$WORK/hand' --app Listy tree | grep -qE 'Window/StandardWindow -?[0-9]+,[0-9]+ 1920x'"
        shot "fullscreen-${page}-left"
    elif [ "$others" = no ]; then
        echo "  (TextEdit can't either: full screen can't be tried on this Mac)"; shot "fullscreen-${page}"
    else
        shot "fullscreen-${page}"; try 50 "Listy fills the screen ($page), as TextEdit does" false
    fi
    wait %% 2>/dev/null; echo "::group::busy with ($page)"; busy "$WORK/full-$page.txt"; echo "::endgroup::"
    try 50 "Listy keeps running ($page)" alive
done
