// swiftc -O lab.swift -o lab
// SWIFTUI_PRINT_TREE=1 ./lab plain > tree.txt; echo $?      134 means it quit. grep -c '(flattened' tree.txt
import AppKit
import SwiftUI

struct Lab: View {
    let what: String
    @State private var on = false
    private let timer = Timer.publish(every: 0.6, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack {
            // Something that moves in the same motion.
            Circle().frame(width: 18, height: 18).offset(x: on ? 70 : -70)
            piece
        }
        .frame(width: 340, height: 150)
        .onReceive(timer) { _ in withAnimation(.easeOut(duration: 0.3)) { on.toggle() } }
    }

    private var piece: AnyView {
        let name = on ? "checkmark" : "plus"
        switch what {
        case "plain": return AnyView(Image(systemName: name))
        case "id": return AnyView(Image(systemName: name).id(name))
        // Add the piece you're not sure about here, under a name of its own.
        default: return AnyView(Text(on ? "One" : "Another"))
        }
    }
}

setvbuf(stdout, nil, _IONBF, 0)
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let window = NSWindow(contentRect: NSRect(x: 240, y: 320, width: 340, height: 150), styleMask: [.titled], backing: .buffered, defer: false)
window.contentView = NSHostingView(rootView: Lab(what: CommandLine.arguments.dropFirst().first ?? ""))
window.level = .floating
window.orderFrontRegardless()
DispatchQueue.main.asyncAfter(deadline: .now() + 4.2) { exit(0) }
app.run()
