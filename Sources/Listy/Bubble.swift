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
            .onChange(of: shown.wrappedValue) { _, up in if !up { NotificationCenter.default.post(name: .listyBubbleClosed, object: nil) } }
    }
}

extension Notification.Name {
    /// A bubble is about to go. (macOS doesn't say that the window under it has the keyboard again.)
    static let listyBubbleClosed = Notification.Name("listyBubbleClosed")
}

/// Nothing to see: behind what's in a bubble, it listens for Esc, and for Return if that saves, as long as that's up.
private struct BubbleKeys: NSViewRepresentable {
    @Binding var shown: Bool
    let save: (@MainActor () -> Void)?
    let drop: (@MainActor () -> Void)?

    func makeNSView(context: Context) -> Listener {
        let v = Listener()
        fill(v)
        return v
    }

    func updateNSView(_ v: Listener, context: Context) { fill(v) }

    private func fill(_ v: Listener) {
        v.shown = $shown
        v.save = save
        v.drop = drop
    }

    static func dismantleNSView(_ v: Listener, coordinator: ()) { v.stop() }

    final class Listener: KeyWatch {
        var shown: Binding<Bool>?
        var save: (@MainActor () -> Void)?
        var drop: (@MainActor () -> Void)?

        override func arrived() { if save != nil { takeKeyboard() } }

        /// A bubble for filling something in gets the keyboard, and the date in it too. (It stayed with the window behind, and on
        /// macOS 27 the arrow keys turned the pages there.) It takes a moment until the bubble is up.
        private func takeKeyboard(tries: Int = 8) {
            runAfter(0.05) { [weak self] in
                guard let self, let window = self.window, self.shown?.wrappedValue == true else { return }
                let date = self.date
                if window.isVisible, let date {
                    if !window.isKeyWindow { window.makeKey() }
                    if !self.isIn(date) { window.makeFirstResponder(date) }
                    if window.isKeyWindow, self.isIn(date) { return }
                }
                if tries > 1 {
                    self.takeKeyboard(tries: tries - 1)
                } else {
                    Demo.log("the bubble has no keyboard: key \(window.isKeyWindow), date \(date != nil)")
                }
            }
        }

        private var date: NSDatePicker? { window?.contentView?.firstInside(NSDatePicker.self) }

        private func isIn(_ date: NSView) -> Bool { (window?.firstResponder as? NSView)?.isDescendant(of: date) == true }

        /// Only a key for the bubble or the window it's on, and not one that a letter still being put together needs.
        override func took(_ event: NSEvent, in at: NSWindow) -> Bool {
            guard let shown, shown.wrappedValue, let window, (at.firstResponder as? NSTextView)?.hasMarkedText() != true else { return false }
            let here = at === window || holds(at)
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
                guard let save, event.isPlain else { return false }
                // (What's half typed counts.)
                window.makeFirstResponder(nil)
                save()
                return true
            default:
                // (Nothing in the bubble has the keyboard yet: the key is for the date.)
                guard save != nil, here, event.isPlain, at !== window || window.firstResponder === window, let date else { return false }
                window.makeKey()
                window.makeFirstResponder(date)
                date.keyDown(with: event)
                return true
            }
        }

        /// Whether the bubble is on this window. (In full screen the toolbar is a window of its own, so a bubble on a button
        /// there isn't on the one that has the keyboard. Esc then left full screen.)
        private func holds(_ at: NSWindow) -> Bool {
            var on = window?.parent
            while let w = on {
                if w === at { return true }
                on = w.parent
            }
            return at.styleMask.contains(.fullScreen) && at.screen === window?.screen
        }
    }
}

/// Return in a date of a form saves it, like everywhere else in the form. (macOS 27 opens a little calendar with it. Once
/// that's up, Return is for the calendar.)
/// Also: with something typed in the form, macOS doesn't let Listy quit under it. (Without that it does, see `Sheets`.)
struct ReturnSaves: NSViewRepresentable {
    var unsaved = false
    let save: () -> Void

    func makeNSView(context: Context) -> Listener {
        let v = Listener()
        v.save = save
        return v
    }

    func updateNSView(_ v: Listener, context: Context) {
        v.save = save
        v.unsaved = unsaved
        v.window?.preventsApplicationTerminationWhenModal = unsaved
    }

    static func dismantleNSView(_ v: Listener, coordinator: ()) { v.stop() }

    final class Listener: KeyWatch {
        var save: (() -> Void)?
        var unsaved = false

        override func took(_ event: NSEvent, in at: NSWindow) -> Bool {
            guard event.keyCode == 36 || event.keyCode == 76, event.isPlain, !event.isARepeat, let save, at === window,
                  at.childWindows?.contains(where: \.isVisible) != true,
                  let here = at.firstResponder as? NSView,
                  sequence(first: here, next: { $0.superview }).contains(where: { $0 is NSDatePicker }) else { return false }
            // (What's half typed counts.)
            at.makeFirstResponder(nil)
            save()
            return true
        }
    }
}

/// What macOS does with every form, question and details in front of a window: it keeps the app from quitting, and the Mac from
/// restarting, without a word. Listy only does that for words you'd lose.
@MainActor
enum Sheets {
    static func start() {
        NotificationCenter.default.addObserver(forName: NSWindow.willBeginSheetNotification, object: nil, queue: .main) { notice in
            MainActor.assumeIsolated {
                // (It's only on the window a moment later. By then a form that was opened with words in it has said so.)
                let home = notice.object as? NSWindow
                DispatchQueue.main.async { [weak home] in
                    guard let sheet = home?.attachedSheet, !holding(sheet) else { return }
                    sheet.preventsApplicationTerminationWhenModal = false
                }
            }
        }
    }

    private static func holding(_ sheet: NSWindow) -> Bool {
        sheet.contentView?.firstInside(ReturnSaves.Listener.self)?.unsaved == true
    }
}

/// Nothing to see: as long as it's in a window, it's asked about every key before anything else gets it.
class KeyWatch: NSView {
    private var monitor: Any?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stop()
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let taken = MainActor.assumeIsolated { () -> Bool in
                guard let self, let at = event.window else { return false }
                return self.took(event, in: at)
            }
            return taken ? nil : event
        }
        arrived()
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    /// It's in its window now.
    func arrived() {}

    /// True when nothing else should see the key.
    func took(_ event: NSEvent, in at: NSWindow) -> Bool { false }
}

extension NSEvent {
    /// Without ⌘, ⌥ or ⌃.
    var isPlain: Bool { modifierFlags.isDisjoint(with: [.command, .option, .control]) }
}

extension NSView {
    /// The first of these in here, however deep.
    func firstInside<V: NSView>(_ kind: V.Type) -> V? {
        for v in subviews {
            if let found = v as? V ?? v.firstInside(kind) { return found }
        }
        return nil
    }
}
