# Macs with other settings: window tabs "always", keyboard navigation, scroll bars that always show, a clock with 24 hours, and more contrast
# with nothing see-through. Each time a short tour: every page, a new task, Settings, and the paper on the desktop.
field="What do you need to do?"
tour() {
    local name="$1" k; shift
    try 101 "$name: it opens" start --demo-page today --demo-desk --demo-desk-view both "$@"
    shot "mac-$name-today" 1100
    hand key cmd+n
    try 101 "$name: ⌘N opens New task" there "$field"
    sleep 0.8; hand type "Robot $name tomorrow 5pm"; sleep 0.6; shot "mac-$name-newtask" 900
    try 101 "$name: Return adds it" hand key return
    try 101 "$name: and closes the window" gone "$field"
    hand key cmd+2; sleep 1.2
    try 101 "$name: it's there, for tomorrow at five, written the same as always" there "~due $(when 1 17)"
    shot "mac-$name-tasks" 1100
    for k in 3 4 5; do hand key "cmd+$k"; sleep 1; shot "mac-$name-page$k" 900; done
    hand key "cmd+,"; sleep 1.5; shot "mac-$name-settings" 1100
    try 101 "$name: Settings is a window of its own" is "$(hand tree | grep -c 'Window/StandardWindow')" 2
    hand key cmd+w; sleep 1
    try 101 "$name: ⌘W closes only that" is "$(hand tree | grep -c 'Window/StandardWindow')" 1
    hand key cmd+1; sleep 1; hand show "Sticky notes" > /dev/null 2>&1; sleep 0.5
    try 101 "$name: a right-click on a note" hand right "Task note: Print NSTP waiver"
    sleep 0.7; try 101 "$name: and Done in its menu" hand choose "Done"
    try 101 "$name: the note goes" gone "Task note: Print NSTP waiver"
    try 101 "$name: still running" alive
}
tour tabs -AppleWindowTabbingMode always
tour clock -AppleICUForce24HourTime 1
tour scrollbars -AppleShowScrollBars Always

# Keyboard navigation: Tab goes to every button too, and Space presses them.
tour keyboard -AppleKeyboardUIMode 2
hand key cmd+2; sleep 1
for _ in 1 2 3 4 5 6 7 8; do hand key tab; sleep 0.25; done
shot mac-keyboard-tab 1100
hand key space; sleep 1; shot mac-keyboard-space 1100
try 101 "keyboard: Tab and Space" alive
hand key esc; sleep 0.5
hand key cmd+n; sleep 1.2; hand type "Robot esc"; sleep 0.3
for _ in 1 2 3; do hand key tab; sleep 0.25; done
shot mac-keyboard-newtask 900
hand key esc
try 101 "keyboard: Esc closes New task from any of its buttons" gone "$field"

# More contrast, nothing see-through, and shapes as well as colors. (Put back afterwards.)
sight() {
    local key
    for key in increaseContrast reduceTransparency differentiateWithoutColor; do defaults write com.apple.universalaccess "$key" -bool "$1" 2>&1; done
    defaults write com.apple.Accessibility DarkenSystemColors -bool "$1" 2>&1
    defaults write com.apple.Accessibility EnhancedBackgroundContrastEnabled -bool "$1" 2>&1
    defaults write com.apple.Accessibility DifferentiateWithoutColor -bool "$1" 2>&1
    sleep 1
    osascript -l JavaScript -e 'ObjC.import("AppKit"); var w = $.NSWorkspace.sharedWorkspace; "More contrast " + w.accessibilityDisplayShouldIncreaseContrast + ", nothing see-through " + w.accessibilityDisplayShouldReduceTransparency + ", not only colors " + w.accessibilityDisplayShouldDifferentiateWithoutColor'
}
quit; sight true
tour contrast
tour contrast-dark --demo-appearance dark
quit; sight false
