// What closes a right-click menu of SwiftUI's while it's open? One window for each way, the menu opened by the program itself.
import AppKit
import SwiftUI
import Combine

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
class Host<C: View>: NSHostingView<C> { override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true } }
/// Hands out a copy of SwiftUI's menu, which SwiftUI doesn't know and can't change while it's open.
final class CopyHost<C: View>: Host<C> {
    override func menu(for event: NSEvent) -> NSMenu? {
        let m = super.menu(for: event)
        if let m { tell("  its menu: \(type(of: m)), delegate \(m.delegate.map { "\(type(of: $0))" } ?? "none"); " + m.items.map { "\($0.title)[\($0.submenu.map { "\($0.items.count) inside, delegate \($0.delegate.map { "\(type(of: $0))" } ?? "none")" } ?? "-")] target \($0.target.map { "\(type(of: $0))" } ?? "none")" }.joined(separator: " | ")) }
        return m?.copy() as? NSMenu
    }
}
func tell(_ s: String) { print(s); fflush(stdout) }

// What's done to a menu while it's open.
var open = false, told = 0
func note(_ what: String) {
    guard open, told < 6 else { return }
    told += 1
    tell("  while open: \(what)")
    if told == 1 { tell(Thread.callStackSymbols.dropFirst(2).prefix(22).map { String($0.dropFirst(4).prefix(150)) }.joined(separator: "\n")) }
}
extension NSMenu {
    @objc func t_removeAll() { note("removeAllItems “\(title)”"); t_removeAll() }
    @objc func t_remove(_ i: Int) { note("removeItem \(i)"); t_remove(i) }
    @objc func t_insert(_ x: NSMenuItem, _ i: Int) { note("insertItem “\(x.title)” \(i)"); t_insert(x, i) }
    @objc func t_cancel() { note("cancelTracking"); t_cancel() }
    @objc func t_cancelW() { note("cancelTrackingWithoutAnimation"); t_cancelW() }
}
extension NSMenuItem { @objc func t_sub(_ m: NSMenu?) { note("setSubmenu on “\(title)”"); t_sub(m) } }
func swap(_ c: AnyClass, _ a: String, _ b: Selector) { if let x = class_getInstanceMethod(c, NSSelectorFromString(a)), let y = class_getInstanceMethod(c, b) { method_exchangeImplementations(x, y) } else { tell("no \(a)") } }
swap(NSMenu.self, "removeAllItems", #selector(NSMenu.t_removeAll)); swap(NSMenu.self, "removeItemAtIndex:", #selector(NSMenu.t_remove(_:)))
swap(NSMenu.self, "insertItem:atIndex:", #selector(NSMenu.t_insert(_:_:))); swap(NSMenu.self, "cancelTracking", #selector(NSMenu.t_cancel))
swap(NSMenu.self, "cancelTrackingWithoutAnimation", #selector(NSMenu.t_cancelW)); swap(NSMenuItem.self, "setSubmenu:", #selector(NSMenuItem.t_sub(_:)))

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let beat = Timer(timeInterval: 2, repeats: true) { _ in model.minute += 1 }
RunLoop.main.add(beat, forMode: .common)
NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { _ in open = true }
NotificationCenter.default.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: nil) { _ in open = false }
let n = Int(CommandLine.arguments[1]) ?? 0, copied = CommandLine.arguments.count > 2
guard n < ways.count else { exit(9) }
tell("== \(n) \(ways[n].0)\(copied ? ", and a copy of the menu" : "")")
let p = Panel(contentRect: NSRect(x: 300, y: 400, width: 260, height: 170), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
p.isReleasedWhenClosed = false
p.title = "Trial"
p.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
let v = AnyView(ways[n].1.padding(20).environmentObject(model))
p.contentView = copied ? CopyHost(rootView: v) : Host(rootView: v)
p.orderFrontRegardless()
let was = model.pick
let watch = model.$pick.dropFirst().sink { tell("  PICKED \($0)") }
app.run()
