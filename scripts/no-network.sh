#!/bin/bash
# Listy without a network: every page, the self-test and a first launch with macOS refusing every connection. Then Listy with
# sample tasks and the network on, watched for a while: it has no reason to connect to anything.
#   ./scripts/no-network.sh build/Listy.app
set -uo pipefail
EXE="${1:?app}/Contents/MacOS/Listy"
OFF='(version 1)(allow default)(deny network-outbound (remote ip "*:*"))'
bad=0
[ -x "$EXE" ] || { echo "No Listy at $1"; exit 1; }
ok() { if [ "$1" -eq 0 ]; then echo "  ok   $2"; else echo "  FAIL $2"; bad=$((bad + 1)); fi; }

# The rule itself first: with it, nothing gets out.
sandbox-exec -p "$OFF" /usr/bin/curl -s -m 5 https://www.apple.com >/dev/null 2>&1
[ $? -ne 0 ]; ok $? "macOS refuses every connection in here"

sandbox-exec -p "$OFF" "$EXE" --self-test > /tmp/listy-offline-test.txt 2>&1
ok $? "the self-test passes ($(tail -1 /tmp/listy-offline-test.txt))"

run() { # run NAME args…: up and still there after a few seconds, with no network
    local name="$1"; shift
    sandbox-exec -p "$OFF" "$EXE" "$@" >/dev/null 2>&1 &
    local pid=$!
    sleep 6
    kill -0 "$pid" 2>/dev/null; ok $? "$name"
    kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
}
for page in today orders calendar prep report connections; do run "page: $page" --demo --demo-page "$page"; done
run "the desktop, with the rail, the notes and the printer" --demo --demo-desk --demo-desk-view both --demo-printer
# (macOS writes down each connection it refuses.)
tries() { log show --last "$1" --style compact --predicate 'eventMessage CONTAINS "network-outbound" AND eventMessage CONTAINS "Listy"' 2>/dev/null | grep -c 'deny'; }
n=$(tries 3m); [ "$n" -eq 0 ]; ok $? "with sample tasks it never tried to connect ($n tries)"
run "a first launch" -ApplePersistenceIgnoreState YES

# With the network on. (Looked at four times a second: a connection is open for longer than that.)
"$EXE" --demo --demo-page today --demo-desk >/dev/null 2>&1 &
pid=$!
: > /tmp/listy-connections.txt
for _ in $(seq 1 120); do lsof -nP -i -a -p "$pid" 2>/dev/null | tail -n +2 >> /tmp/listy-connections.txt; sleep 0.25; done
kill -0 "$pid" 2>/dev/null; ok $? "still running after half a minute with the network on"
kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
[ ! -s /tmp/listy-connections.txt ]; ok $? "with sample tasks it connects to nothing"
sort -u /tmp/listy-connections.txt | head -5
echo "$bad failed"
[ "$bad" -eq 0 ]
