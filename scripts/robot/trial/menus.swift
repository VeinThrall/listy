// What closes a right-click menu of SwiftUI's while it's open? One window for each way, the menu opened by the program itself.
import AppKit
import SwiftUI

final class Model: ObservableObject { @Published var minute = 0; @Published var pick = 1 }
let model = Model()

struct Simple: View { var body: some View { Button("One") {}; Button("Two") {} } }
struct Nested: View {
    @EnvironmentObject var m: Model
    var body: some View {
        Button("Hide") {}
        Divider()
        Menu { Picker("P", selection: $m.pick) { ForEach(0..<4) { Text("Item \($0)").tag($0) } }.pickerStyle(.inline).labelsHidden() } label: { Label("Desktop", systemImage: "printer") }
    }
}
struct Clock: View { var body: some View { TimelineView(.periodic(from: .now, by: 2)) { c in Text("\(c.date.timeIntervalSince1970)") } } }
struct Ticker: View {
    @State private var n = 0
    let t = Timer.publish(every: 2, on: .main, in: .common).autoconnect()
    var body: some View { Text("tick \(n)").onReceive(t) { _ in n += 1 } }
}
struct Listener: View { @EnvironmentObject var m: Model; var body: some View { Text("minute \(m.minute)") } }
struct Pad: View { var body: some View { RoundedRectangle(cornerRadius: 9).fill(Color.orange).frame(width: 200, height: 100).contentShape(Rectangle()) } }
struct Apart<V: View>: NSViewRepresentable {
    let v: V
    func makeNSView(context: Context) -> NSHostingView<V> { NSHostingView(rootView: v) }
    func updateNSView(_ n: NSHostingView<V>, context: Context) {}
}
struct Parent<M: View>: View {
    @State private var n = 0
    let menu: M
    let t = Timer.publish(every: 2, on: .main, in: .common).autoconnect()
    var body: some View { VStack { Pad().contextMenu { menu }; Text("parent \(n)") }.onReceive(t) { _ in n += 1 } }
}
struct Wide: View {     // the menu's own view is drawn again
    @State private var n = 0
    let t = Timer.publish(every: 2, on: .main, in: .common).autoconnect()
    var body: some View { Pad().opacity(n % 2 == 0 ? 1 : 0.9).contextMenu { Nested() }.onReceive(t) { _ in n += 1 } }
}
struct Inside: View {   // what's in the menu changes
    @EnvironmentObject var m: Model
    var body: some View { Pad().contextMenu { Button("minute \(m.minute)") {}; Nested() } }
}
struct WithField: View {
    @State private var s = ""
    var body: some View { VStack { Pad().contextMenu { Nested() }; Clock(); TextField("What", text: $s).textFieldStyle(.plain) } }
}
struct Grouped: View { var body: some View { VStack { Pad().contextMenu { Nested() }; Clock() }.help("Drag").environment(\.colorScheme, .light) } }

struct Same<V: View>: View, Equatable { let v: V; nonisolated static func == (a: Same, b: Same) -> Bool { true }; var body: some View { v } }
struct Quiet: View {     // a menu that listens to nothing: what's picked goes straight to the model
    var body: some View {
        Button("Hide") {}
        Divider()
        Menu { ForEach(0..<4) { n in Button("Item \(n)") { model.pick = n } } } label: { Label("Desktop", systemImage: "printer") }
    }
}
let ways: [(String, AnyView)] = [
    ("a clock beside it, the menu listens to nothing", AnyView(VStack { Pad().contextMenu { Quiet() }; Clock() })),
    ("a clock beside it, the same one (Equatable)", AnyView(VStack { Same(v: Pad().contextMenu { Nested() }).equatable(); Clock() })),
    ("a clock beside it, the menu's the same one (Equatable)", AnyView(VStack { Pad().contextMenu { Same(v: Nested()).equatable() }; Clock() })),
    ("nothing changes", AnyView(VStack { Pad().contextMenu { Nested() }; Text("still") })),
    ("a clock beside it, plain menu", AnyView(VStack { Pad().contextMenu { Simple() }; Clock() })),
    ("a clock beside it, menu with a submenu", AnyView(VStack { Pad().contextMenu { Nested() }; Clock() })),
    ("something beside it changes by itself", AnyView(VStack { Pad().contextMenu { Nested() }; Ticker() })),
    ("something beside it listens to a model the menu listens to", AnyView(VStack { Pad().contextMenu { Nested() }; Listener() })),
    ("the view around both is drawn again", AnyView(Parent(menu: Nested()))),
    ("the view around both is drawn again, plain menu", AnyView(Parent(menu: Simple()))),
    ("the view with the menu is drawn again", AnyView(Wide())),
    ("what's in the menu changes", AnyView(Inside())),
    ("a clock in a view of its own", AnyView(VStack { Pad().contextMenu { Nested() }; Apart(v: Clock()).frame(width: 200, height: 20) })),
    ("the menu in a view of its own", AnyView(VStack { Apart(v: Pad().contextMenu { Nested() }.environmentObject(model)).frame(width: 200, height: 100); Clock() })),
    ("a clock and a text field", AnyView(WithField())),
    ("a clock, colors fixed", AnyView(Grouped())),
]

final class Panel: NSPanel { override var canBecomeKey: Bool { true } }
final class Host<C: View>: NSHostingView<C> { override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true } }

var opened = Date(), by: [String] = []
extension NSMenu {
    @objc func told_cancelTracking() { by.append("cancelTracking\n" + Thread.callStackSymbols.dropFirst().prefix(28).joined(separator: "\n")); told_cancelTracking() }
    @objc func told_cancelWithout() { by.append("cancelTrackingWithoutAnimation\n" + Thread.callStackSymbols.dropFirst().prefix(28).joined(separator: "\n")); told_cancelWithout() }
}
func swap(_ a: Selector, _ b: Selector) { if let x = class_getInstanceMethod(NSMenu.self, a), let y = class_getInstanceMethod(NSMenu.self, b) { method_exchangeImplementations(x, y) } }
swap(#selector(NSMenu.cancelTracking), #selector(NSMenu.told_cancelTracking))
swap(#selector(NSMenu.cancelTrackingWithoutAnimation), #selector(NSMenu.told_cancelWithout))

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let beat = Timer(timeInterval: 2, repeats: true) { _ in model.minute += 1 }
RunLoop.main.add(beat, forMode: .common)
var shown = false
var root: NSMenu?
NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { n in if root == nil { root = n.object as? NSMenu; opened = Date() } }

/// How many menus are on the screen (each is a window).
func menus() -> Int {
    (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).filter { $0[kCGWindowOwnerPID as String] as? Int32 == getpid() && $0[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.popUpMenuWindow)) }.count
}
func key(_ code: CGKeyCode) { for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)?.post(tap: .cghidEventTap) } }
func run(_ i: Int) {
    guard i < ways.count else { exit(0) }
    let (name, view) = ways[i]
    let p = Panel(contentRect: NSRect(x: 300, y: 400, width: 260, height: 170), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.isReleasedWhenClosed = false
    p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    p.contentView = Host(rootView: view.padding(20).environmentObject(model))
    p.orderFrontRegardless()
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
        root = nil; by = []
        // (If nothing closes it, this does.)
        let end = Timer(timeInterval: 7, repeats: false) { _ in by.append("the program"); root?.cancelTracking() }
        RunLoop.main.add(end, forMode: .common)
        // Down, down, right: that opens the one inside. Then how many there are, twice a second.
        var seen = ""
        for (n, code) in [125, 125, 124].enumerated() {
            RunLoop.main.add(Timer(timeInterval: 0.4 + 0.15 * Double(n), repeats: false) { _ in key(CGKeyCode(code)) }, forMode: .common)
        }
        let look = Timer(timeInterval: 0.5, repeats: true) { _ in seen += "\(menus())" }
        RunLoop.main.add(look, forMode: .common)
        let at = NSPoint(x: 130, y: 110)
        let e = NSEvent.mouseEvent(with: .rightMouseDown, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: p.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        p.sendEvent(e)
        let open = Date().timeIntervalSince(opened)
        end.invalidate(); look.invalidate()
        print(root == nil ? "NO MENU" : by.first == "the program" ? "stays open" : String(format: "CLOSES after %.1f s", open), seen, "-", name)
        if let why = by.first, why != "the program" { print(why) }
        fflush(stdout)
        p.orderOut(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { run(i + 1) }
    }
}
DispatchQueue.main.async { run(0) }
app.run()
