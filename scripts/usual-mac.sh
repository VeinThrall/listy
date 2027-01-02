#!/bin/bash
# GitHub's Macs come with Reduce Motion and Reduce Transparency on. Most people have them off, so this turns them off there,
# before Listy is opened to be looked at. (Only on GitHub: on your own Mac it changes nothing.)
seen() { osascript -l JavaScript -e 'ObjC.import("AppKit"); var w = $.NSWorkspace.sharedWorkspace; "Reduce Motion " + (w.accessibilityDisplayShouldReduceMotion ? "on" : "off") + ", Reduce Transparency " + (w.accessibilityDisplayShouldReduceTransparency ? "on" : "off")' 2>&1; }
echo "This Mac: $(seen)"
[ "${GITHUB_ACTIONS:-}" = "true" ] || exit 0
for key in reduceMotion reduceTransparency; do defaults write com.apple.universalaccess "$key" -bool false 2>&1; done
defaults write com.apple.Accessibility ReduceMotionEnabled -bool false 2>&1
defaults write com.apple.Accessibility EnhancedBackgroundContrastEnabled -bool false 2>&1
sleep 1
echo "Now: $(seen)"
# The ones with macOS 27 have a screen of 1024 by 768, smaller than any Mac's of the last years: it gets the size of the others.
wide="$(osascript -l JavaScript -e 'ObjC.import("AppKit"); $.NSScreen.mainScreen.frame.size.width' 2>/dev/null)"
if [ "${wide%%.*}" -lt 1400 ] 2>/dev/null && [ -z "${SMALL_SCREEN:-}" ]; then
    tool="$(mktemp -d)/screens"
    clang -fobjc-arc -framework AppKit "$(dirname "$0")/robot/screens.m" -o "$tool" && "$tool" size 1920 1080 | sort | uniq -c
fi
