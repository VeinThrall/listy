# Your own picture as the background, from macOS's own window for picking a file.
. "$HERE/real.sh"
fresh
mkdir -p "$HOME/Pictures"; mine="$HOME/Pictures/Robot picture.png"; other="$HOME/Pictures/Robot other.jpg"
cp Support/Rooms/*/*.png "$WORK/" 2>/dev/null
sips -s format png "$(ls Support/Rooms/*/*.* | grep -iE '\.(png|jpe?g|heic|webp)$' | head -1)" --out "$mine" >/dev/null 2>&1
sips -s format jpeg "$mine" --out "$other" >/dev/null 2>&1; ls -la "$HOME/Pictures" | grep Robot
# pick FILE: in the window that's open now.
pick() {
    sleep 4; frozen 20; shot "picker-$(date +%s)"
    hand key cmd+shift+g; sleep 1.5; hand type "$1"; sleep 1; hand key return; sleep 2; shot "picked-$(date +%s)"
    hand press --role button "Use as background" || hand key return
    sleep 2
}
pictures() { find "$DATA" "$HOME/Library/Mobile Documents" -name 'background-*' 2>/dev/null; }
settings_page Look; hand show "Your own picture" >/dev/null
hand press --role button "Your own picture" &
presses=$!
pick "$mine"; wait "$presses"
try 132 "your own picture is on" saved backgroundID image
name="$(setting backgroundImageName)"; pictures
try 132 "Listy keeps its own copy" cmp "$mine" "$(pictures | head -1)"
hand key cmd+1; sleep 1; shot picture-today
settings_page Look; hand show "How dark the picture is" >/dev/null
was="$(setting backgroundDim)"; hand more --role slider "How dark the picture is"; sleep 1
try 132 "darker ($was, now $(setting backgroundDim))" test "$was" != "$(setting backgroundDim)"
sleep 1; hand press --role button "Your own picture" &
presses=$!
pick "$other"; wait "$presses"; pictures
try 132 "another one takes its place" test "$(setting backgroundImageName)" != "$name"
try 132 "and the first copy is gone" test "$(pictures | wc -l | tr -d ' ')" = 1
quit; real; shot picture-after
try 132 "still there after opening again" saved backgroundID image
settings_page Look; hand show "Remove the picture" >/dev/null
try 132 "Remove the picture" hand press --role button "Remove the picture"; sleep 1
try 132 "it's off" saved backgroundID none
try 132 "Listy's copy is gone" test -z "$(pictures)"
try 132 "yours isn't" test -s "$mine"
offline
