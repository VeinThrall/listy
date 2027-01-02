# Listy in full screen: does its window get there, is Esc for what's open and only then for the window, and does it come back.
# GitHub's macOS 26 Macs often don't get a window there at all: TextEdit does, but one that's new to them stays small on a black screen,
# also a plain one with nothing in it. So the plain one goes first, and only if that gets there has Listy to.
# big APP: its window is as large as the screen. (While macOS is on its way, there's an empty one that large with no name.)
big() { hand --app "$1" tree | grep -m1 -qE 'Window/StandardWindow -?[0-9]+,[0-9]+ 1920x(9[0-9][0-9]|10[0-9][0-9]) '; }
small() { ! big "$1"; }
# gets APP: it's there within half a minute.
gets() {
    local from=$SECONDS
    while [ $((SECONDS - from)) -lt 30 ]; do big "$1" && { echo "  ($1 fills the screen after $((SECONDS - from)) s)"; return 0; }; sleep 2; done
    echo "$1 doesn't fill the screen: $(hand --app "$1" tree | grep '^Window/' | tr '\n' ';')" >&2; return 1
}
cat > "$WORK/Plain.swift" <<'SWIFT'
import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let w = NSWindow(contentRect: NSRect(x: 400, y: 300, width: 600, height: 400), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
w.title = "Plain"; w.collectionBehavior = .fullScreenPrimary; w.makeKeyAndOrderFront(nil); app.activate()
DispatchQueue.main.asyncAfter(deadline: .now() + 3) { w.toggleFullScreen(nil) }
DispatchQueue.main.asyncAfter(deadline: .now() + 120) { exit(0) }
app.run()
SWIFT
plain=no
if swiftc -o "$WORK/Plain" "$WORK/Plain.swift"; then
    "$WORK/Plain" & sleep 6; gets Plain && plain=yes
    shot fullscreen-plain; pkill -x Plain; sleep 5
fi
start --demo-page orders
hand menu View "Enter Full Screen" || hand key ctrl+cmd+f
if gets Listy; then
    sleep 1; shot fullscreen-listy
    try 55 "in full screen the tasks' pictures open" hand press "How your tasks look"
    sleep 1.2; shot fullscreen-panel; hand key esc; sleep 3
    try 55 "Esc closes them" gone "On the desktop"
    try 55 "and Listy still fills the screen" big Listy
    hand key cmd+n; sleep 1.5; try 26 "a new task there" there "What do you need to do?"
    hand key esc; sleep 2; try 26 "Esc closes only that" gone "What do you need to do?"
    try 26 "and Listy still fills the screen" big Listy
    hand menu View "Exit Full Screen" || hand key ctrl+cmd+f
    sleep 5; shot fullscreen-left; try 50 "and its window comes back" small Listy
elif [ "$plain" = yes ]; then
    shot fullscreen-listy; try 50 "Listy fills the screen, as a plain window does" false
else
    shot fullscreen-listy; say "  (not tried: on this Mac a plain window doesn't get to full screen either)"
fi
try 50 "Listy keeps running" alive
