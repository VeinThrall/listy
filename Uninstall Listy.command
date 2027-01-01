#!/bin/bash
# Double-click to remove Listy, its settings and its saved data from this Mac.
set -uo pipefail
answer="${LISTY_ANSWER_REMOVE:-}"
[ -n "$answer" ] || answer="$(osascript -e 'button returned of (display dialog "Remove Listy and everything it saved on this Mac (served tickets, your own tasks, settings)? Your calendars are not touched." buttons {"Cancel", "Remove"} default button "Cancel" with title "Listy")' 2>/dev/null)"
[ "$answer" = "Remove" ] || exit 0
if pgrep -x Listy >/dev/null 2>&1; then
    pkill -TERM -x Listy >/dev/null 2>&1 || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x Listy >/dev/null 2>&1 || break; sleep 1; done
    pkill -KILL -x Listy >/dev/null 2>&1 || true
fi
rm -rf "/Applications/Listy.app" "$HOME/Applications/Listy.app" 2>/dev/null
# (Another account on this Mac may have put it there, or macOS may keep Terminal from removing apps.)
for app in "/Applications/Listy.app" "$HOME/Applications/Listy.app"; do
    [ -e "$app" ] || continue
    echo "macOS didn't let this remove $app. Drag it to the Trash in Finder, then open this again. Nothing you saved was deleted."
    exit 1
done
[ -L "$HOME/Desktop/Listy" ] && rm -f "$HOME/Desktop/Listy"
# Take its tile out of the Dock, leaving every other tile as it was. (macOS is asked for the Dock's list and given it back:
# the file on the disk can be older than the list macOS holds, and stopping macOS's settings service to make it read the
# file again once brought Listy's own settings back after they were deleted.)
if defaults read com.apple.dock persistent-apps 2>/dev/null | grep -q "/Listy.app/"; then
    list="$(mktemp -d)/dock.plist"
    if defaults export com.apple.dock "$list" 2>/dev/null; then
        n="$(/usr/libexec/PlistBuddy -c "Print :persistent-apps" "$list" 2>/dev/null | grep -a -c "tile-data" || true)"
        for ((i = n - 1; i >= 0; i--)); do
            url="$(/usr/libexec/PlistBuddy -c "Print :persistent-apps:$i:tile-data:file-data:_CFURLString" "$list" 2>/dev/null || true)"
            case "$url" in */Listy.app/*) /usr/libexec/PlistBuddy -c "Delete :persistent-apps:$i" "$list" >/dev/null 2>&1 ;; esac
        done
        defaults import com.apple.dock "$list" >/dev/null 2>&1 && killall Dock >/dev/null 2>&1 || true
    fi
    rm -f "$list"
fi
rm -rf "$HOME/Library/Application Support/Listy"
defaults delete local.listy.app >/dev/null 2>&1 || true
rm -f "$HOME/Library/Preferences/local.listy.app.plist"
# What macOS keeps for Listy: its web cache, and the cookies and pages of the AnimoSpace sign-in window.
rm -rf "$HOME/Library/Caches/local.listy.app" "$HOME/Library/WebKit/local.listy.app" \
    "$HOME/Library/HTTPStorages/local.listy.app" "$HOME/Library/HTTPStorages/local.listy.app.binarycookies" \
    "$HOME/Library/Saved Application State/local.listy.app.savedState"
for item in sign-ins sign-ins-saving accessCode canvasSession canvasToken canvasFeedURL googleClientSecret googleRefreshToken googleICSURL; do
    security delete-generic-password -s "Listy" -a "$item" >/dev/null 2>&1 || true
    security delete-generic-password -s "AnimoDeadlines" -a "$item" >/dev/null 2>&1 || true
done
for left in "$HOME/Library/Mobile Documents/com~apple~CloudDocs/Listy" "$HOME/Documents/Listy Prep"; do
    [ -d "$left" ] && echo "Still there, in case you need it: $left"
done
echo "Listy has been removed. If you had connected Google to an earlier Listy, you can end that at myaccount.google.com/permissions."
