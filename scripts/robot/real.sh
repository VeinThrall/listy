# For the parts that try the real app, without sample data: a copy of Listy that takes invites made here, its update notice on
# this Mac, and calendars to read. Each of those parts loads this. (Never on your own Mac: see try.sh.)
[ -n "${GITHUB_ACTIONS:-}" ] || { echo "Only on GitHub's Macs."; exit 1; }
REAL="/Applications/Listy.app"
ID="local.listy.app"
DATA="$HOME/Library/Application Support/Listy"
NOTICE="$WORK/notice"
KEY="$WORK/key"
MAKER="$WORK/Calendar maker.app"
RELEASE="$(plutil -extract ListyRelease raw "$APP/Contents/Info.plist")"

# The copy: the same program with another key to check invites with, and the notice from this Mac.
make_real() {
    if [ -f "$KEY" ]; then notice; online; return; fi
    local public; public="$("$WORK/invite" new "$KEY")" || return 1
    rm -rf "$REAL"; cp -R "$APP" "$REAL"
    plutil -replace ListyAccessKey -string "$public" "$REAL/Contents/Info.plist"
    plutil -replace ListyStatusURL -string "http://localhost:8765/status.json" "$REAL/Contents/Info.plist"
    plutil -replace NSAppTransportSecurity -json '{"NSAllowsLocalNetworking":true}' "$REAL/Contents/Info.plist"
    codesign --force --options runtime --entitlements Support/Release.entitlements --sign - "$REAL" 2>/dev/null
    codesign --verify --strict "$REAL" || return 1
    warm
    notice; online
}
# A question with the app's picture on it (NSAlert) waits for the Mac's icon service, which takes minutes here the first time
# an app is asked about. So it's asked before, and timed: for Listy, and for an app of Apple's.
warm() {
    cat > "$WORK/icon.swift" <<'S'
import AppKit
setbuf(stdout, nil)
for path in CommandLine.arguments.dropFirst() {
    let from = Date()
    let icon = NSWorkspace.shared.icon(forFile: path)
    let drawn = icon.cgImage(forProposedRect: nil, context: nil, hints: nil) != nil
    print("  icon of \(path): \(drawn), \(String(format: "%.1f", Date().timeIntervalSince(from))) s")
}
S
    swiftc -O "$WORK/icon.swift" -o "$WORK/icon" || return 0
    local app
    for app in /System/Applications/Chess.app "$APP" "$REAL"; do
        soon 25 "$WORK/icon" "$app" && continue
        echo "  no icon of $app within 25 s"
        unstick; soon 25 "$WORK/icon" "$app" || echo "  still none"
    done
    return 0
}
# The icon service starts over.
unstick() { sudo killall -9 iconservicesagent iconservicesd 2>&1 | head -2; sleep 1; }
# notice [OLDEST ALLOWED] [SWITCHED-OFF INVITE]: what the update notice says from now on.
notice() { mkdir -p "$NOTICE"; "$WORK/invite" notice "$KEY" "$RELEASE" "${1:-$RELEASE}" "${2:-}" > "$NOTICE/status.json"; }
# (Not python3 -m http.server: that asks for this Mac's name first, which takes half a minute here.)
online() {
    [ -n "${SERVER:-}" ] && return 0
    python3 -c '
import functools, http.server as h, socketserver, sys
class Quick(h.ThreadingHTTPServer):
    def server_bind(self):
        socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = "localhost", 8765
Quick(("127.0.0.1", 8765), functools.partial(h.SimpleHTTPRequestHandler, directory=sys.argv[1])).serve_forever()' "$NOTICE" > "$WORK/server.txt" 2>&1 &
    SERVER=$!
    for _ in $(seq 1 40); do curl -s -o /dev/null -m 1 http://localhost:8765/status.json && return 0; sleep 0.25; done
    echo "the notice isn't served" >&2; return 1
}
# soon SECONDS PROGRAM…: stopped if it takes longer. (Some of macOS's own wait for a password.)
soon() { perl -e 'alarm shift; exec @ARGV' "$@"; }
offline() { [ -n "${SERVER:-}" ] && kill "$SERVER" 2>/dev/null; wait "${SERVER:-}" 2>/dev/null; SERVER=""; }
invite() { "$WORK/invite" make "$KEY" "$RELEASE" "$@"; }

# As on a Mac that never had Listy.
wipe() {
    quit
    defaults delete "$ID" >/dev/null 2>&1
    rm -rf "$DATA" "$HOME/Documents/Listy Prep" "$HOME/Library/Saved Application State/$ID.savedState"
}
# Opens the real Listy and waits for its window.
real() {
    quit
    pkill -x Listy; sleep 0.5
    open "$REAL" --args -ApplePersistenceIgnoreState YES "$@"
    for _ in $(seq 1 40); do PID="$(pgrep -n -x Listy)" && break; sleep 0.25; done
    sleep 3
    alive
}
force_quit() { [ -n "$PID" ] && kill -9 "$PID"; sleep 1; PID=""; }
# switch NAME: presses the switch in that row.
switch() { hand press --role checkbox --by "$1" "0|1"; }
settings_page() { hand key "cmd+,"; sleep 1.2; hand press --role button "$1"; sleep 1; }
# setting NAME: what's saved in the settings.
setting() {
    defaults export "$ID" - 2>/dev/null | python3 -c '
import json, plistlib, sys
d = plistlib.loads(sys.stdin.buffer.read())
v = json.loads(d.get("config", b"{}")).get(sys.argv[1])
print(json.dumps(v) if not isinstance(v, str) else v)' "$1"
}
saved() { local got; for _ in $(seq 1 12); do got="$(setting "$1")"; [ "$got" = "$2" ] && return 0; sleep 0.25; done; is "$got" "$2"; }
paste_invite() {
    printf '%s' "$1" | pbcopy
    hand click --role textfield "Your invite" && hand key cmd+a cmd+v && sleep 0.8 && hand press --role button "Open Listy"
}

# MARK: Calendars

# answer APP yes|no|ask: what macOS keeps about that app and the calendars, as if you'd answered its question, or it never asked.
TCC="$HOME/Library/Application Support/com.apple.TCC/TCC.db"
answer() {
    sqlite3 "$TCC" "delete from access where service='kTCCServiceCalendar' and client='$1'"
    local value=2; [ "$2" = no ] && value=0
    [ "$2" = ask ] || sqlite3 "$TCC" "insert into access (service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier, flags) values ('kTCCServiceCalendar', '$1', 0, $value, 3, 1, 'UNUSED', 0)"
    pkill -x tccd; sleep 1
}
# calendars make|list: prints what's in the Mac's calendars.
calendars() {
    if [ ! -d "$MAKER" ]; then
        mkdir -p "$MAKER/Contents/MacOS"
        swiftc -O "$HERE/calendars.swift" -o "$MAKER/Contents/MacOS/maker" || return 1
        cat > "$MAKER/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>local.robot.calendars</string><key>CFBundleExecutable</key><string>maker</string>
<key>CFBundlePackageType</key><string>APPL</string><key>NSCalendarsFullAccessUsageDescription</key><string>To test Listy.</string></dict></plist>
P
        codesign --force --sign - "$MAKER" 2>/dev/null
        answer local.robot.calendars yes
    fi
    rm -f "$WORK/calendars.txt"
    open -n "$MAKER" --args "$WORK/calendars.txt" "$1"
    for _ in $(seq 1 60); do [ -f "$WORK/calendars.txt" ] && break; sleep 0.25; done
    cat "$WORK/calendars.txt" || { pkill -x maker; return 1; }
}
# windows_of_macos: whose windows are on the screen now, to find the one macOS asks in.
windows_of_macos() { swift "$HERE/whose.swift"; }
# A Listy that's just been signed in to, past the setup.
fresh() { make_real && wipe && real && paste_invite "$(invite 30)" && there "Skip the setup" && hand press "Skip the setup" && sleep 1.5; }
new_task() { hand key cmd+n && sleep 1.2 && hand type "$1" && sleep 0.6 && hand key return && sleep 1.5; }
kept_task() { for _ in $(seq 1 12); do grep -rqs "$1" "$DATA" && return 0; sleep 0.25; done; echo "“$1” isn't in Listy's files" >&2; return 1; }

# frozen SECONDS: says how long Listy takes to answer again, and what it was doing meanwhile, if it's longer than that.
frozen() {
    local from; from="$(date +%s)"
    hand tree | grep -q Window && { echo "it answers"; return 0; }
    sample "$PID" 2 -mayDie > "$OUT/frozen-$from.txt" 2>/dev/null
    echo "::group::what Listy is doing"; sed -n '/Call graph/,/Total number/p' "$OUT/frozen-$from.txt" | head -150 | cut -c1-220; echo "::endgroup::"
    unstick
    for _ in $(seq 1 60); do hand tree | grep -q Window && break; sleep 1; done
    echo "it didn't answer for $(($(date +%s) - from)) s" >&2
    [ $(($(date +%s) - from)) -le "$1" ]
}
