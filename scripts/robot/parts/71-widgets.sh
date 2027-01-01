# The version made in Xcode, with the widget and what Siri knows. (The .dmg has neither, see docs/GUIDE.md.)
. "$HERE/real.sh"
echo "::group::Xcode"; HOMEBREW_NO_AUTO_UPDATE=1 brew install xcodegen 2>&1 | tail -2; xcodegen generate
xcodebuild -project Listy.xcodeproj -scheme Listy -configuration Release -derivedDataPath "$WORK/xcode" CODE_SIGNING_ALLOWED=NO TeamIdentifierPrefix=robot. build > "$WORK/xcode.txt" 2>&1; code=$?
grep -E "error:|warning: .*(ntent|idget)|BUILD" "$WORK/xcode.txt" | sort -u | head -40; echo "::endgroup::"
try 0 "it builds in Xcode" test $code = 0
XAPP="$WORK/xcode/Build/Products/Release/Listy.app"
[ -d "$XAPP" ] || return 0
find "$XAPP/Contents" -maxdepth 3 -not -path "*Sounds*" | head -12
known="$(cat "$XAPP"/Contents/Resources/Metadata.appintents/*.actionsdata 2>/dev/null)"
for t in "Add a task" "What's next" "Mark my next task done" "Start the focus timer"; do try 0 "Siri knows “${t}”" has "$known" "$t"; done
try 0 "with the phrases" has "$known" "Get cooking in"
APP="$XAPP"; rm -f "$KEY"
for k in ListyAppGroup; do plutil -extract $k raw "$APP/Contents/Info.plist"; plutil -replace $k -string robot.listy "$APP/Contents/Info.plist"; plutil -replace $k -string robot.listy "$APP/Contents/PlugIns/ListyWidget.appex/Contents/Info.plist"; done
for n in Listy Widget; do sed 's/\$(TeamIdentifierPrefix)/robot./' "Support/$n.entitlements" > "$WORK/$n.entitlements"; done
codesign --force --sign - --entitlements "$WORK/Widget.entitlements" "$APP/Contents/PlugIns/ListyWidget.appex"
sign_real() { codesign --force --sign - --entitlements "$WORK/Listy.entitlements" "$REAL" && codesign --verify --strict "$REAL"; }
fresh; shot xcode-version
BOX="$HOME/Library/Group Containers/robot.listy"
new_task "Robot widget today 11:58pm"; new_task "Robot other today 11:59pm"; sleep 3
ls -la "$BOX"; python3 -m json.tool "$BOX/widget.json" | head -60
try 0 "the widget is told about the tasks" grep -q "Robot widget" "$BOX/widget.json"
sleep 3; pluginkit -m -A -v -i local.listy.app.widget
try 0 "macOS knows the widget" has "$(pluginkit -m -A -i local.listy.app.widget)" "listy"
# What a press on the widget's circle does: it leaves the task's name in the box, and tells Listy.
cat > "$WORK/press.swift" <<'P'
import Foundation
let box = URL(fileURLWithPath: CommandLine.arguments[1])
let d = try JSONSerialization.jsonObject(with: Data(contentsOf: box.appendingPathComponent("widget.json"))) as! [String: Any]
let all = (d["upcoming"] as? [[String: Any]] ?? []) + (d["overdue"] as? [[String: Any]] ?? [])
let id = all.first { ($0["title"] as? String ?? "").contains("Robot widget") }!["id"] as! String
try JSONEncoder().encode([id]).write(to: box.appendingPathComponent("widget-inbox.json"))
DistributedNotificationCenter.default().postNotificationName(Notification.Name("local.listy.widgetServe"), object: nil, userInfo: nil, deliverImmediately: true)
RunLoop.main.run(until: Date().addingTimeInterval(1)); print("pressed", id)
P
swiftc "$WORK/press.swift" -o "$WORK/press" && "$WORK/press" "$BOX"; sleep 4; shot widget-pressed
try 0 "pressed on the widget, it's done in Listy" gone "~Robot widget, due" 4
try 0 "the widget is told" test "$(python3 -c 'import json,sys; print(sum("Robot widget" in i["title"] for i in json.load(open(sys.argv[1]))["upcoming"]))' "$BOX/widget.json")" = 0
try 0 "the box is empty again" test ! -e "$BOX/widget-inbox.json"
hand key cmd+1; hand press --by "~Robot other" --role button "Done"; sleep 5
try 0 "one done in Listy goes from the widget too" test "$(grep -c "Robot other" "$BOX/widget.json")" = 0
quit
echo "::group::its own checks"; "$APP/Contents/MacOS/Listy" --self-test 2>&1 | tail -4; echo "::endgroup::"
offline
