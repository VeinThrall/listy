# (For finding out only.) The parts after this one run with motion and see-through panes, as on most people's Macs.
./scripts/usual-mac.sh
try U1 "motion is on" sh -c '! ./scripts/usual-mac.sh | tail -1 | grep -q "Motion on"'
