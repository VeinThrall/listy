# (Only for looking into two things; not kept.)
. "$HERE/real.sh"
pics() { # NAME COUNT PAUSE
    for i in $(seq 10 $((9 + $2))); do screencapture -x "$WORK/$1-$i.png"; sleep "$3"; done
    for i in $(seq 10 $((9 + $2))); do sips -Z 480 -s format jpeg -s formatOptions 45 "$WORK/$1-$i.png" --out "$OUT/$1-$i.jpg" >/dev/null 2>&1
        echo "SCREENSHOT-BEGIN $1-$i"; base64 -b 120 -i "$OUT/$1-$i.jpg"; echo "SCREENSHOT-END $1-$i"; done; }
opening() { open --env DYLD_INSERT_LIBRARIES="$WORK/noicons.dylib" "$REAL" --args -ApplePersistenceIgnoreState YES; pics "$1" 14 0.3; PID="$(pgrep -n -x Listy)"; sleep 6; shot "$1-later" 700
    echo "--- $1: what's said to be there"; hand tree | grep -iE "clean|cooking|Robot|Reading" | head -20; quit; }
fresh; new_task "Robot homework tomorrow 5pm"; quit
opening few
opening again
rm -rf "$DATA"; mkdir -p "$DATA"; defaults write "$ID" config -data "$(python3 "$HERE/older.py" "$DATA")"
opening many
# macOS's answer about the calendars, as a program that's open sees it.
W="$WORK/Watcher.app"; mkdir -p "$W/Contents/MacOS"
cat > "$WORK/watch.swift" <<'S'
import AppKit
import EventKit
let out = URL(fileURLWithPath: CommandLine.arguments[1]); var said = ""
let store = EKEventStore()
store.requestFullAccessToEvents { _, _ in }
for i in 0..<40 {
    RunLoop.main.run(until: Date().addingTimeInterval(1))
    let n = store.events(matching: store.predicateForEvents(withStart: Date().addingTimeInterval(-86_400 * 3), end: Date().addingTimeInterval(86_400 * 30), calendars: nil)).count
    let m = EKEventStore().events(matching: store.predicateForEvents(withStart: Date().addingTimeInterval(-86_400 * 3), end: Date().addingTimeInterval(86_400 * 30), calendars: nil)).count
    said += "\(i) status \(EKEventStore.authorizationStatus(for: .event).rawValue) events \(n) new store \(m)\n"
    try? said.write(to: out, atomically: true, encoding: .utf8)
}
S
swiftc -O "$WORK/watch.swift" -o "$W/Contents/MacOS/watch"
plutil -create xml1 "$W/Contents/Info.plist"
for kv in CFBundleIdentifier:local.robot.watch CFBundleExecutable:watch CFBundlePackageType:APPL "NSCalendarsFullAccessUsageDescription:To test Listy."; do plutil -insert "${kv%%:*}" -string "${kv#*:}" "$W/Contents/Info.plist"; done
codesign --force --sign - "$W"
calendars make >/dev/null; answer local.robot.watch yes
open -n "$W" --args "$WORK/watch.txt"; sleep 8
echo "at 8: tccutil reset"; tccutil reset Calendar local.robot.watch; sleep 10
echo "at 18: yes"; answer local.robot.watch yes; sleep 8
echo "at 27: no"; answer local.robot.watch no; sleep 16
cat "$WORK/watch.txt"; offline
