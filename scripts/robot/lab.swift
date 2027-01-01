// (For finding out only.) Small pieces of SwiftUI, one at a time in a window of their own, changed in the middle of a motion.
// The robot's part `lab` runs each one and says whether the program stopped, and whether macOS drew it with RenderBox.
//   lab list      the names
//   lab NAME      shows that piece for four seconds and changes it five times
import AppKit
import SwiftUI

let names = [
    "nothing", "text-still", "text-moves", "text-fades", "text-grows", "text-comes",
    "text-plain", "text-byvalue", "text-identity", "text-opacity", "text-interpolate", "text-numeric",
    "text-noanim", "text-id", "text-newfor", "text-animnil",
    "text-color", "text-newcolor", "text-weight", "text-strike", "text-size", "text-unmoved",
    "symbol-still", "symbol-plain", "symbol-identity", "symbol-replace", "symbol-newfor", "symbol-pair", "symbol-color",
    "symbol-weight", "symbol-fades", "button-title", "label-title", "piece-id", "number-plain", "number-newfor",
]

extension View {
    func newFor<What: Hashable>(_ what: What) -> some View { transaction { $0.animation = nil }.id(what) }
}

struct Lab: View {
    let what: String
    @State private var on = false
    @State private var n = 1
    private let timer = Timer.publish(every: 0.6, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 14) {
            // Something that moves in the same motion, as in Listy.
            Circle().fill(.blue).frame(width: 18, height: 18).offset(x: on ? 70 : -70)
            piece.frame(height: 40)
        }
        .frame(width: 340, height: 150)
        .animation(what == "text-byvalue" ? .easeOut(duration: 0.3) : nil, value: what == "text-byvalue" ? n : 0)
        .onReceive(timer) { _ in
            if what == "text-byvalue" || what == "text-unmoved" { on.toggle(); n += 1 } else { withAnimation(.easeOut(duration: 0.3)) { on.toggle(); n += 1 } }
        }
    }

    private var words: String { on ? "Business Case Analysis" : "Water the plants" }
    private var symbol: String { on ? "checkmark" : "plus" }

    private var piece: AnyView {
        switch what {
        case "nothing": return AnyView(Color.clear)
        // What should be fine: the words stay what they are.
        case "text-still": return AnyView(Text("To do"))
        case "text-moves": return AnyView(Text("To do").offset(x: on ? 40 : -40))
        case "text-fades": return AnyView(Text("To do").opacity(on ? 1 : 0.3))
        case "text-grows": return AnyView(Text("To do").scaleEffect(on ? 1.3 : 1))
        case "text-comes": return AnyView(ZStack { if on { Text("To do").transition(.opacity) } })
        // Words that become other words.
        case "text-plain", "text-byvalue", "text-unmoved": return AnyView(Text(words))
        case "text-identity": return AnyView(Text(words).contentTransition(.identity))
        case "text-opacity": return AnyView(Text(words).contentTransition(.opacity))
        case "text-interpolate": return AnyView(Text(words).contentTransition(.interpolate))
        case "text-numeric": return AnyView(Text("\(n)").contentTransition(.numericText()))
        case "text-noanim": return AnyView(Text(words).transaction { $0.animation = nil })
        case "text-id": return AnyView(Text(words).id(on))
        case "text-newfor": return AnyView(Text(words).newFor(on))
        case "text-animnil": return AnyView(Text(words).animation(nil, value: on))
        // The same words, looking different.
        case "text-color": return AnyView(Text("To do").foregroundStyle(on ? Color.red : Color.blue))
        case "text-newcolor":
            // (A color that's made again each time, so SwiftUI takes it for another one.)
            let ink = Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .white : .black })
            return AnyView(Text("To do \(n % 1)").foregroundStyle(ink))
        case "text-weight": return AnyView(Text("To do").fontWeight(on ? .bold : .regular))
        case "text-strike": return AnyView(Text("To do").strikethrough(on))
        case "text-size": return AnyView(Text("To do").font(.system(size: on ? 20 : 13)))
        // Symbols.
        case "symbol-still": return AnyView(Image(systemName: "plus").foregroundStyle(.red))
        case "symbol-plain": return AnyView(Image(systemName: symbol))
        case "symbol-identity": return AnyView(Image(systemName: symbol).contentTransition(.identity))
        case "symbol-replace": return AnyView(Image(systemName: symbol).contentTransition(.symbolEffect(.replace)))
        case "symbol-newfor": return AnyView(Image(systemName: symbol).newFor(symbol))
        case "symbol-pair":
            return AnyView(ZStack { Image(systemName: "plus").opacity(on ? 0 : 1); Image(systemName: "checkmark").opacity(on ? 1 : 0) })
        case "symbol-color": return AnyView(Image(systemName: "plus").foregroundStyle(on ? Color.red : Color.blue))
        case "symbol-weight": return AnyView(Image(systemName: "plus").fontWeight(on ? .bold : .regular))
        case "symbol-fades": return AnyView(Image(systemName: "plus").opacity(on ? 1 : 0.3))
        // What Listy is made of.
        case "button-title": return AnyView(Button(on ? "Start using Listy" : "Next") {})
        case "label-title": return AnyView(Label(words, systemImage: symbol))
        case "piece-id":
            return AnyView(ZStack {
                HStack { Image(systemName: symbol); Text(words) }
                    .id(n)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            })
        case "number-plain": return AnyView(Text("\(n)").monospacedDigit())
        case "number-newfor": return AnyView(Text("\(n)").monospacedDigit().newFor(n))
        default: return AnyView(Text("?"))
        }
    }
}

setvbuf(stdout, nil, _IONBF, 0)
let what = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "list"
if what == "list" {
    print(names.joined(separator: " "))
    exit(0)
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let window = NSWindow(contentRect: NSRect(x: 240, y: 320, width: 340, height: 150), styleMask: [.titled], backing: .buffered, defer: false)
window.title = what
window.contentView = NSHostingView(rootView: Lab(what: what))
window.level = .floating
window.orderFrontRegardless()
app.activate(ignoringOtherApps: true)
DispatchQueue.main.asyncAfter(deadline: .now() + 4.2) { exit(0) }
app.run()
