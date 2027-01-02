import AppKit
import SwiftUI

extension View {
    /// A bubble that points at what you clicked. Use it instead of `.popover`: Esc closes it too, like a click beside it does.
    /// By itself macOS leaves the keyboard with the window behind, so Esc did nothing there, or closed what the bubble hung on.
    func bubble<Content: View>(_ shown: Binding<Bool>, edge: Edge = .bottom, @ViewBuilder content: @escaping () -> Content) -> some View {
        popover(isPresented: shown, arrowEdge: edge) { content().background(EscCloses(shown: shown)) }
    }
}

/// Nothing to see: behind what's in a bubble, it listens for Esc as long as that's up.
private struct EscCloses: NSViewRepresentable {
    @Binding var shown: Bool

    func makeNSView(context: Context) -> Listener {
        let v = Listener()
        v.shown = $shown
        return v
    }

    func updateNSView(_ v: Listener, context: Context) { v.shown = $shown }

    static func dismantleNSView(_ v: Listener, coordinator: ()) { v.stop() }

    final class Listener: NSView {
        var shown: Binding<Bool>?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let taken = MainActor.assumeIsolated { self?.took(event) ?? false }
                return taken ? nil : event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        /// Only an Esc for the bubble or the window it's on, and not one that a letter still being put together needs.
        private func took(_ event: NSEvent) -> Bool {
            guard event.keyCode == 53, let shown, shown.wrappedValue, let window, let at = event.window,
                  at === window || at === window.parent,
                  (at.firstResponder as? NSTextView)?.hasMarkedText() != true else { return false }
            shown.wrappedValue = false
            return true
        }
    }
}
