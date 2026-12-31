# Which way of writing a switch in a row of Settings can be pressed by VoiceOver.
P="$WORK/Switches.app"; mkdir -p "$P/Contents/MacOS"
cat > "$WORK/switches.swift" <<'S'
import SwiftUI
struct Row: View {
    let name: String
    @State var on = true
    @State var volume = 0.5
    func t() -> some View { Toggle(name, isOn: $on).toggleStyle(.switch) }
    @ViewBuilder func slider() -> some View { if on { Slider(value: $volume).frame(width: 100).accessibilityLabel("v") } }
    var body: some View {
        switch name {
        case "A": LabeledContent { HStack { slider(); t().controlSize(.mini).labelsHidden() } } label: { Text(name + " row") }
        case "B": LabeledContent { HStack { slider(); t().labelsHidden() } } label: { Text(name + " row") }
        case "C": LabeledContent { HStack { slider(); t().controlSize(.small).labelsHidden() } } label: { Text(name + " row") }
        case "D": HStack { Text(name + " row"); Spacer(); slider(); t().controlSize(.mini).labelsHidden() }
        case "F": LabeledContent { HStack { slider(); t().controlSize(.mini).labelsHidden().accessibilityAction { on.toggle() } } } label: { Text(name + " row") }
        case "G": LabeledContent { HStack { slider(); t().controlSize(.mini).labelsHidden().accessibilityRepresentation { Toggle(name, isOn: $on) } } } label: { Text(name + " row") }
        case "H": LabeledContent { t().controlSize(.mini).labelsHidden() } label: { Text(name + " row") }
        case "I": LabeledContent { HStack { slider(); Toggle(isOn: $on) { EmptyView() }.toggleStyle(.switch).controlSize(.mini).accessibilityLabel(name) } } label: { Text(name + " row") }
        case "J": t().controlSize(.mini)
        default: LabeledContent { HStack { slider(); t().controlSize(.mini).labelsHidden() }.accessibilityElement(children: .contain) } label: { Text(name + " row") }
        }
    }
}
@main struct Probe: App {
    var body: some Scene { Window("Switches", id: "w") { Form { ForEach(Array("ABCDFGHIJK").map(String.init), id: \.self) { Row(name: $0) } }.formStyle(.grouped).frame(width: 600, height: 700) } }
}
S
swiftc -O -parse-as-library "$WORK/switches.swift" -o "$P/Contents/MacOS/Switches" 2>&1 | grep error
cat > "$P/Contents/Info.plist" <<'X'
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>local.robot.switches</string><key>CFBundleExecutable</key><string>Switches</string>
<key>CFBundleName</key><string>Switches</string><key>CFBundlePackageType</key><string>APPL</string><key>LSMinimumSystemVersion</key><string>14.0</string></dict></plist>
X
open "$P"; sleep 4; shot switches
hand --app Switches tree
state() { hand --app Switches names --role checkbox "$1" | grep -oE '“[01]”' | head -1; }
for v in A B C D F G H I J K; do
    a="$(state $v)"; hand --app Switches press --role checkbox "$v"; sleep 0.7; b="$(state $v)"
    hand --app Switches press --role checkbox "$v"; sleep 0.7; echo "  $v: $a, pressed $b, again $(state $v)"
done
pkill -x Switches
