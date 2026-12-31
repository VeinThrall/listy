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
