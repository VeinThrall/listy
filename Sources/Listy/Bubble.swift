import AppKit
import SwiftUI

extension View {
    /// A bubble that points at what you clicked. Use it instead of `.popover`: Esc closes it too, like a click beside it does.
    /// By itself macOS leaves the keyboard with the window behind, so Esc did nothing there, or closed what the bubble hung on.
    /// With `save`, it's for filling something in: it takes the keyboard as it opens, and Return saves, wherever in it you are.
    /// `drop` is for Esc: what you changed goes back to how it was, before it closes.
    func bubble<Content: View>(_ shown: Binding<Bool>, edge: Edge = .bottom, save: (@MainActor () -> Void)? = nil,
                               drop: (@MainActor () -> Void)? = nil, @ViewBuilder content: @escaping () -> Content) -> some View {
        popover(isPresented: shown, arrowEdge: edge) { content().background(BubbleKeys(shown: shown, save: save, drop: drop)) }
    }
}

/// Nothing to see: behind what's in a bubble, it listens for Esc, and for Return if that saves, as long as that's up.
private struct BubbleKeys: NSViewRepresentable {
    @Binding var shown: Bool
    let save: (@MainActor () -> Void)?
    let drop: (@MainActor () -> Void)?

    func makeNSView(context: Context) -> Listener {
        let v = Listener()
        v.shown = $shown
        v.save = save
        v.drop = drop
        return v
    }

    func updateNSView(_ v: Listener, context: Context) {
        v.shown = $shown
        v.save = save
        v.drop = drop
    }

    static func dismantleNSView(_ v: Listener, coordinator: ()) { v.stop() }

    final class Listener: NSView {
        var shown: Binding<Bool>?
        var save: (@MainActor () -> Void)?
        var drop: (@MainActor () -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let taken = MainActor.assumeIsolated { self?.took(event) ?? false }
                return taken ? nil : event
            }
            // (On a desktop note it stayed with the note, and the arrow keys turned the pages of Listy's window.)
            if save != nil { runAfter(0.05) { [weak self] in self?.window?.makeKey() } }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        /// Only a key for the bubble or the window it's on, and not one that a letter still being put together needs.
        private func took(_ event: NSEvent) -> Bool {
            guard let shown, shown.wrappedValue, let window, let at = event.window,
                  (at.firstResponder as? NSTextView)?.hasMarkedText() != true else { return false }
            let here = at === window || at === window.parent
            switch event.keyCode {
            case 53 where here:
                if let drop {
                    // (A half-typed date counts as soon as the keyboard leaves it, and goes back too.)
                    window.makeFirstResponder(nil)
                    drop()
                }
                shown.wrappedValue = false
                return true
            // (Also in the little calendar macOS puts over a date. It kept Return for itself, and opened and closed with it.)
            case 36 where here || at.parent === window, 76 where here || at.parent === window:
                guard let save, event.modifierFlags.isDisjoint(with: [.command, .option, .control]) else { return false }
                // (What's half typed counts.)
                window.makeFirstResponder(nil)
                save()
                return true
            default:
                return false
            }
        }
    }
}
