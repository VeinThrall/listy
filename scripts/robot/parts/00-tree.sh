# (For finding out only.) The parts after this one run with motion, as on most people's Macs, and everything SwiftUI draws is
# written down, so that what macOS redraws with RenderBox in the middle of a motion can be listed (treescan.py).
./scripts/usual-mac.sh
TREE=1
sw_vers | tail -2
try T1 "motion is on" sh -c '! ./scripts/usual-mac.sh | tail -1 | grep -q "Motion on"'
