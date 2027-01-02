# Your own picture as the background, from macOS's own window for picking a file.
. "$HERE/real.sh"
fresh
mkdir -p "$HOME/Pictures"; mine="$HOME/Pictures/Robot picture.png"; other="$HOME/Pictures/Robot other.jpg"
cp Support/Rooms/*/*.png "$WORK/" 2>/dev/null
sips -s format png "$(ls Support/Rooms/*/*.* | grep -iE '\.(png|jpe?g|heic|webp)$' | head -1)" --out "$mine" >/dev/null 2>&1
sips -s format jpeg "$mine" --out "$other" >/dev/null 2>&1; ls -la "$HOME/Pictures" | grep Robot
pictures() { find "$DATA" -name 'background-*' 2>/dev/null; }
# (macOS's window for picking a file never opens on GitHub's Macs: Listy waits for macOS's own part of it. So the picture is put
# where Listy keeps its copy, as if it had been picked.)
quit; cp "$mine" "$DATA/background-1.png"
python3 - "$ID" <<'P'
import json, plistlib, subprocess, sys
me = sys.argv[1]
d = plistlib.loads(subprocess.check_output(["defaults", "export", me, "-"]))
c = json.loads(d["config"]); c["backgroundID"] = "image"; c["backgroundImageName"] = "background-1.png"
d["config"] = json.dumps(c).encode()
subprocess.run(["defaults", "import", me, "-"], input=plistlib.dumps(d), check=True)
P
real
try 132 "your own picture is on" saved backgroundID image
hand key cmd+1; sleep 1; shot picture-today
settings_page Look; hand show "How dark the picture is" >/dev/null
was="$(setting backgroundDim)"; hand more --role slider "How dark the picture is"; sleep 1
try 132 "darker ($was, now $(setting backgroundDim))" test "$was" != "$(setting backgroundDim)"
hand press --role button "Sand"; sleep 1
try 132 "a color instead" saved backgroundID sand
hand press --role button "Your own picture"; sleep 1
try 132 "and back to the picture, without picking it again" saved backgroundID image
quit; real; shot picture-after
try 132 "still there after opening again" saved backgroundID image
settings_page Look; hand show "Remove the picture" >/dev/null
try 132 "Remove the picture" hand press --role button "Remove the picture"; sleep 1
try 132 "it's off" saved backgroundID none
try 132 "Listy's copy is gone" test -z "$(pictures)"
try 132 "yours isn't" test -s "$mine"
offline
