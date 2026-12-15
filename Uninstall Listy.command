#!/bin/bash
# Double-click to remove Listy, its settings and its saved data from this Mac.
set -uo pipefail
answer="${ANIMO_ANSWER_REMOVE:-}"
[ -n "$answer" ] || answer="$(osascript -e 'button returned of (display dialog "Remove Listy and everything it saved on this Mac (served tickets, your own tasks, settings)? Your Canvas, Google and Apple accounts are not touched." buttons {"Cancel", "Remove"} default button "Cancel" with title "Listy")' 2>/dev/null)"
[ "$answer" = "Remove" ] || exit 0
if pgrep -x AnimoDeadlines >/dev/null 2>&1; then
    pkill -TERM -x AnimoDeadlines >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x AnimoDeadlines >/dev/null 2>&1 || break; sleep 1; done
    pkill -KILL -x AnimoDeadlines >/dev/null 2>&1 || true
fi
# Listy, and the same app under its old name, Animo Deadlines.
rm -rf "/Applications/Listy.app" "$HOME/Applications/Listy.app" "/Applications/Animo Deadlines.app" "$HOME/Applications/Animo Deadlines.app"
[ -L "$HOME/Desktop/Listy" ] && rm -f "$HOME/Desktop/Listy"
[ -L "$HOME/Desktop/Animo Deadlines" ] && rm -f "$HOME/Desktop/Animo Deadlines"
# Take its tile out of the Dock, leaving every other tile as it was.
plist="$HOME/Library/Preferences/com.apple.dock.plist"
if [ -f "$plist" ] && defaults read com.apple.dock persistent-apps 2>/dev/null | grep -q "/Listy.app/\|/Animo%20Deadlines.app/"; then
    n="$(/usr/libexec/PlistBuddy -c "Print :persistent-apps" "$plist" 2>/dev/null | grep -c "tile-data" || true)"
    for ((i = n - 1; i >= 0; i--)); do
        url="$(/usr/libexec/PlistBuddy -c "Print :persistent-apps:$i:tile-data:file-data:_CFURLString" "$plist" 2>/dev/null || true)"
        case "$url" in */Listy.app/*|*/Animo%20Deadlines.app/*) /usr/libexec/PlistBuddy -c "Delete :persistent-apps:$i" "$plist" >/dev/null 2>&1 ;; esac
    done
    killall cfprefsd >/dev/null 2>&1 || true
    killall Dock >/dev/null 2>&1 || true
fi
rm -rf "$HOME/Library/Application Support/AnimoDeadlines"
defaults delete local.animodeadlines.app >/dev/null 2>&1 || true
for item in canvasSession canvasToken canvasFeedURL googleClientSecret googleRefreshToken googleICSURL; do
    security delete-generic-password -s "AnimoDeadlines" -a "$item" >/dev/null 2>&1 || true
done
echo "Listy has been removed. To also revoke Google access, visit myaccount.google.com/permissions."
