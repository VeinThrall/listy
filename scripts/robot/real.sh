# For the parts that try the real app, without sample data: a copy of Listy that takes invites made here, its update notice on
# this Mac, and calendars to read. Each of those parts loads this. (Never on your own Mac: see try.sh.)
[ -n "${GITHUB_ACTIONS:-}" ] || { echo "Only on GitHub's Macs."; exit 1; }
REAL="/Applications/Listy.app"
ID="local.listy.app"
DATA="$HOME/Library/Application Support/Listy"
NOTICE="$WORK/notice"
KEY="$WORK/key"
RELEASE="$(plutil -extract ListyRelease raw "$APP/Contents/Info.plist")"

# The copy: the same program with another key to check invites with, and the notice from this Mac.
make_real() {
    [ -f "$KEY" ] && return 0
    local public; public="$("$WORK/invite" new "$KEY")" || return 1
    rm -rf "$REAL"; cp -R "$APP" "$REAL"
    plutil -replace ListyAccessKey -string "$public" "$REAL/Contents/Info.plist"
    plutil -replace ListyStatusURL -string "http://localhost:8765/status.json" "$REAL/Contents/Info.plist"
    plutil -replace NSAppTransportSecurity -json '{"NSAllowsLocalNetworking":true}' "$REAL/Contents/Info.plist"
    codesign --force --options runtime --entitlements Support/Release.entitlements --sign - "$REAL" 2>/dev/null
    codesign --verify --strict "$REAL" || return 1
    notice; online
}
# notice [OLDEST ALLOWED] [SWITCHED-OFF INVITE]: what the update notice says from now on.
notice() { mkdir -p "$NOTICE"; "$WORK/invite" notice "$KEY" "$RELEASE" "${1:-$RELEASE}" "${2:-}" > "$NOTICE/status.json"; }
online() { [ -n "${SERVER:-}" ] && return 0; python3 -m http.server 8765 --bind 127.0.0.1 --directory "$NOTICE" > "$WORK/server.txt" 2>&1 & SERVER=$!; sleep 1; }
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
    open "$REAL" --args -ApplePersistenceIgnoreState YES "$@"
    for _ in $(seq 1 40); do PID="$(pgrep -n -x Listy)" && break; sleep 0.25; done
    sleep 3
    alive
}
force_quit() { [ -n "$PID" ] && kill -9 "$PID"; sleep 1; PID=""; }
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
    hand click "Your invite" && hand key cmd+a cmd+v && sleep 0.5 && hand press --role button "Open Listy"
}

# MARK: Calendars

MAKER="$WORK/Calendar maker.app"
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
    fi
    rm -f "$WORK/calendars.txt"
    open -n "$MAKER" --args "$WORK/calendars.txt" "$1"
    for _ in $(seq 1 60); do
        [ -f "$WORK/calendars.txt" ] && break
        allow_calendars 2>/dev/null
        sleep 0.5
    done
    cat "$WORK/calendars.txt"
}
# macOS's own question.
allow_calendars() { hand --app UserNotificationCenter press "Allow Full Access|Allow"; }
refuse_calendars() { hand --app UserNotificationCenter press "Don’t Allow|Don't Allow"; }
