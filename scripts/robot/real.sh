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
    clang -fobjc-arc -dynamiclib -framework AppKit "$HERE/noicons.m" -o "$WORK/noicons.dylib" 2>&1 | grep -i error
    sign_real || return 1
    notice; online
}
# (Without the hardened runtime, which would keep noicons out.)
sign_real() { codesign --force --entitlements Support/Release.entitlements --sign - "$REAL" 2>/dev/null; codesign --verify --strict "$REAL"; }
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
    open --env DYLD_INSERT_LIBRARIES="$WORK/noicons.dylib" "$REAL" --args -ApplePersistenceIgnoreState YES "$@"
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
# macOS 27 keeps that list out of reach, but there its question does come up, also on GitHub's Macs: so it's asked, and pressed.
by_hand() { [ ! -f "$TCC" ]; }
question() { [ -x "$WORK/question" ] || swiftc -O "$HERE/question.swift" -o "$WORK/question" || return 1; "$WORK/question" "$@"; }
answer() {
    if by_hand; then
        [ "$1" = "$ID" ] && quit
        tccutil reset Calendar "$1"
        [ "$1" = "$ID" ] && [ "$2" != ask ] || return 0
        [ -f "$WORK/asks.dylib" ] || clang -fobjc-arc -dynamiclib -framework AppKit -framework EventKit "$HERE/asks.m" -o "$WORK/asks.dylib" || return 1
        rm -f "$WORK/asked.txt"
        open -n --env DYLD_INSERT_LIBRARIES="$WORK/asks.dylib" --env ASKS_TO="$WORK/asked.txt" "$REAL"
        question "$2"
        for _ in $(seq 1 20); do [ -f "$WORK/asked.txt" ] && break; sleep 0.25; done
        cat "$WORK/asked.txt"; pkill -x Listy; sleep 1
        return 0
    fi
    sqlite3 "$TCC" "delete from access where service='kTCCServiceCalendar' and client='$1'"
    local value=2; [ "$2" = no ] && value=0
    [ "$2" = ask ] || sqlite3 "$TCC" "insert into access (service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier, flags) values ('kTCCServiceCalendar', '$1', 0, $value, 3, 1, 'UNUSED', 0)"
    pkill -x tccd; sleep 1
}
# calendars make|add|list: prints what's in the Mac's calendars.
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
    by_hand && [ ! -f "$WORK/maker-asked" ] && { question yes >&2; touch "$WORK/maker-asked"; }
    for _ in $(seq 1 60); do [ -f "$WORK/calendars.txt" ] && break; sleep 0.25; done
    cat "$WORK/calendars.txt" || { pkill -x maker; return 1; }
}
# windows_of_macos: whose windows are on the screen now, to find the one macOS asks in.
windows_of_macos() { swift "$HERE/whose.swift"; }
# put NAME VALUE: changes one of the settings. (Only while Listy is closed.)
put() {
    python3 - "$ID" "$1" "$2" <<'P'
import json, plistlib, subprocess, sys
me, name, value = sys.argv[1:]
d = plistlib.loads(subprocess.check_output(["defaults", "export", me, "-"]))
c = json.loads(d["config"]); c[name] = value
d["config"] = json.dumps(c).encode()
subprocess.run(["defaults", "import", me, "-"], input=plistlib.dumps(d), check=True)
P
}
# A Listy that's just been signed in to, past the setup, and on Manila's time. (This Mac's own is another one.)
fresh() {
    make_real && wipe && real && paste_invite "$(invite 30)" && there "Skip the setup" && hand press "Skip the setup" && sleep 1.5
    quit; put timeZoneID Asia/Manila; real
}
new_task() { hand key cmd+n && sleep 1.2 && hand type "$1" && sleep 0.6 && hand key return && sleep 1.5; }
kept_task() { for _ in $(seq 1 12); do grep -rqs "$1" "$DATA" && return 0; sleep 0.25; done; echo "“$1” isn't in Listy's files" >&2; return 1; }

# MARK: The clock

# own_clock: the Mac's clock is ours from here on.   true_clock: it's right again.
steady() { python3 -c "import time; print(int(time.monotonic()))"; }   # (Goes on, whatever the clock says.)
own_clock() { really="$(date -u +%s)"; from="$(steady)"; sudo systemsetup -setusingnetworktime off 2>&1 | head -1; }
true_clock() {
    sudo date -u "$(date -u -r $((really + $(steady) - from)) +%m%d%H%M%Y.%S)"
    sudo systemsetup -setusingnetworktime on 2>&1 | head -1
}
# mac_clock "YYYY-MM-DD HH:MM:SS": it's then, in Manila.
mac_clock() { sudo date -u "$(TZ=Asia/Manila date -j -f "%Y-%m-%d %H:%M:%S" "$1" +%s | xargs -I{} date -u -r {} +%m%d%H%M%Y.%S)"; }
# asleep "YYYY-MM-DD HH:MM:SS": Listy stands still until then, as on a Mac that sleeps.
asleep() { kill -STOP "$PID"; sleep 1.5; mac_clock "$1"; kill -CONT "$PID"; sleep 2; echo "now it's $(manila)"; }

# frozen SECONDS: says how long Listy takes to answer again, and what it was doing meanwhile, if it's longer than that.
frozen() {
    local from; from="$(date +%s)"
    hand tree | grep -q Window && { echo "it answers"; return 0; }
    sample "$PID" 2 -mayDie > "$OUT/frozen-$from.txt" 2>/dev/null
    echo "::group::what Listy is doing"; sed -n '/Call graph/,/Total number/p' "$OUT/frozen-$from.txt" | head -150 | cut -c1-220; echo "::endgroup::"
    for _ in $(seq 1 60); do hand tree | grep -q Window && break; sleep 1; done
    echo "it didn't answer for $(($(date +%s) - from)) s" >&2
    [ $(($(date +%s) - from)) -le "$1" ]
}
