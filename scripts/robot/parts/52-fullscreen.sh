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
# other APP: a window of it is up, and then in full screen. (Its window has to be there first, or this says nothing either.)
worked=""; tried=""
other() {
    for _ in $(seq 1 30); do hand --app "$1" tree 2>/dev/null | grep -q '^Window/StandardWindow' && break; sleep 1; done
    hand --app "$1" tree | grep '^Window/' | head -3
    hand --app "$1" tree | grep -q '^Window/StandardWindow' || { echo "  ($1 has no window: no comparison)"; return; }
    osascript -e "tell application \"$1\" to activate" > /dev/null; sleep 1
    hand --app "$1" menu View "Enter Full Screen" || hand key ctrl+cmd+f
    tried="$tried $1"; look "$1" "$1" && worked="$worked $1"
    shot "fullscreen-$1"
}
echo "text" > "$WORK/some.txt"; open -a TextEdit "$WORK/some.txt"; other TextEdit; pkill -x TextEdit; sleep 5
listy() {
    local page="$1"
    start --demo-page "$page"; for i in $(seq 1 "$2"); do sleep 45; shot "fullscreen-dock-$i" 700; done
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
    elif [[ "$tried" == *Plain* && "$worked" != *Plain* ]]; then
        echo "  (a plain window doesn't get there either: full screen can't be tried on this Mac)"; shot "fullscreen-${page}"
    else
        shot "fullscreen-${page}"; try 50 "Listy fills the screen ($page), as${worked:- other apps} can" false
    fi
    wait %% 2>/dev/null; echo "::group::busy with ($page)"; busy "$WORK/full-$page.txt"; echo "::endgroup::"
    try 50 "Listy keeps running ($page)" alive
}
# First once Listy has been up for a few minutes, then right away. (Perhaps GitHub's Macs have to have an app's icon before the Dock can
# take its window to full screen: they take minutes for one they don't know.)
listy calendar 5
# (The smallest window there is, so it's macOS alone that takes it there.)
cat > "$WORK/Plain.swift" <<'SWIFT'
import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let w = NSWindow(contentRect: NSRect(x: 400, y: 300, width: 600, height: 400), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
w.title = "Plain"; w.collectionBehavior = .fullScreenPrimary; w.makeKeyAndOrderFront(nil); app.activate()
DispatchQueue.main.asyncAfter(deadline: .now() + 3) { w.toggleFullScreen(nil) }
DispatchQueue.main.asyncAfter(deadline: .now() + 60) { exit(0) }
app.run()
SWIFT
# (The window itself says it's in full screen at once. Whether it is, is only seen from outside.)
if swiftc -o "$WORK/Plain" "$WORK/Plain.swift"; then
    "$WORK/Plain" & sleep 6; tried="$tried Plain"; look Plain "a plain window" && worked="$worked Plain"
    shot fullscreen-Plain; pkill -x Plain; sleep 5
fi
echo "  (full screen tried with:${tried:- nothing}. It worked with:${worked:- none of them})"
listy orders 0
