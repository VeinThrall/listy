# Every switch, menu and button in Settings, the way VoiceOver presses them. (That can do something else than a click.)
. "$HERE/real.sh"
fresh
# changes NAME KEY COMMAND…: what's saved is something else afterwards.
changes() {
    local name="$1" key="$2" was now; shift 2
    was="$(setting "$key")"
    try 131 "press: $name" "$@"
    for _ in $(seq 1 12); do now="$(setting "$key")"; [ "$now" != "$was" ] && break; sleep 0.25; done
    try 131 "$name changes (${was:0:40}, now ${now:0:40})" test "$was" != "$now"
}
# menu_of LABEL ITEM NOW: the menu in that row, which says NOW.
menu_of() { hand press --role popupbutton --by "$1" "$3" || return 1; sleep 0.7; hand press --role menuitem "$2"; }
settings_page General
echo '::group::General'; hand tree; echo '::endgroup::'
changes "Shortcut" peekKey menu_of "Shortcut" "⌃⌥L" "⌃⌥Space"
for s in "Tab at the edge of the screen:peekTab" "Never in the Dock:hideDockIcon" "Keep running in the menu bar:keepInMenuBar"; do
    changes "${s%:*}" "${s#*:}" switch "${s%:*}"; changes "${s%:*} again" "${s#*:}" switch "${s%:*}"
done
changes "Volume" soundVolume hand less --role slider "Volume"
changes "Sounds" soundEffects hand press --role checkbox "Sounds"
changes "Sounds again" soundEffects hand press --role checkbox "Sounds"
changes "Look ahead" daysAhead hand more --role incrementor --by "~Look ahead" "30"
changes "Look back" daysBack hand less --role incrementor --by "~Look back" "14"
changes "Refresh" refreshMinutes hand more --role incrementor --by "~Refresh every" "15"
changes "Term starts" termStart hand less --role incrementor --by "Term starts" "~"
changes "Term ends" termEnd hand more --role incrementor --by "Term ends" "~"
changes "Time zone" timeZoneID menu_of "Time zone" "Asia/Tokyo" "Asia/Manila"
hand tree | grep -i "stepper\|incrementor\|datefield\|slider\|popup" | head -30
shot press-general

settings_page Look
echo '::group::Look'; hand tree; echo '::endgroup::'
changes "Receipt printer" deskPrinter switch "Receipt printer"
changes "On the desktop" taskNotesOnDesktop switch "On the desktop"
changes "On the desktop again" taskNotesOnDesktop switch "On the desktop"
changes "Sticky notes" tasksView hand press --role button "Sticky notes"
sleep 0.5
changes "12 on the desktop" deskNoteCount hand press --role radiobutton "12"
changes "Both" tasksView hand press --role button "Both"
changes "From the right" tapeWay hand press "From the right"
changes "UP colors" school hand press --role button "UP colors"
changes "Dark" appearance hand press --role button "Dark"
for b in "Sand" "Midnight"; do hand show "$b" >/dev/null; changes "$b" backgroundID hand press --role button "$b"; done
shot press-background
hand press --role button "General"; sleep 0.8; hand press --role button "Look"; sleep 1
changes "Corner café" railLook hand press --role button "Corner café"
sleep 1; shot press-room
changes "in a room, From the left" tapeWay hand press "From the left"
changes "in a room, Light" appearance hand press --role button "Light"
changes "Kitchen" railLook hand press --role button "Kitchen"

settings_page Reminders
echo '::group::Reminders'; hand tree; echo '::endgroup::'
changes "Remind me" reminderLead menu_of "Remind me" "1 hour before" "Off"
changes "Start reviewing" examHeadsUpDays menu_of "Start reviewing" "1 week before" "3 days before"
changes "Save my prep sheet" autoPrep switch "Save my prep sheet that day"
changes "Daily report" dailyReport hand press --role checkbox "Daily report"
changes "Daily report again" dailyReport hand press --role checkbox "Daily report"
changes "Daily report at" dailyReportMinute hand more --role incrementor --by "Daily report at" "0.5"
# (For finding out only: off, on again, and turned at once, three times over.)
for _ in 1 2 3; do
    hand press --role checkbox "Daily report"; sleep 0.6; hand press --role checkbox "Daily report"
    hand more --role incrementor --by "Daily report at" "0.5"; echo "WAITED turn said $?"
done
sed 's/^/WAITED /' /tmp/hand-waited.txt
changes "Weekly" reportDay menu_of "Weekly" "~Friday" "Sunday evening"
shot press-reminders

settings_page Stations
echo '::group::Stations'; hand tree; echo '::endgroup::'
changes "Move down" stations hand press --role button "Move down"
changes "Move up" stations hand press --role button --nth 2 "Move up"
hand press --role button "Color: Blue"; sleep 1; shot press-color; hand tree | grep -i -A20 popover | head -30
changes "a color" stations hand press --role button "Rose"
hand key esc; sleep 0.6
changes "Add a station" stations hand press "Add a station"
changes "Delete" stations hand press --role button --nth 1 "Delete"
try 131 "Undo after deleting a station" hand press "Undo"
shot press-stations

settings_page Privacy
echo '::group::Privacy'; hand tree; echo '::endgroup::'
hand value --role checkbox --by "Exam Prep folder too" "0|1"
switch "Exam Prep folder too"; sleep 0.5
try 131 "Exam Prep folder too" has "$(hand names --role checkbox --by "Exam Prep folder too" "0|1" | head -1)" "“1”"
hand tree | grep -i "prep folder" -A2 | head
hand press --role button "Sign out"; sleep 1.2
try 131 "Sign out asks" there "~Sign out of Listy on this Mac"
hand press "Cancel"
offline
