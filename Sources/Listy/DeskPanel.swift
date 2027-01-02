import AppKit

// The windows that paper on the desktop lives in: sticky notes, the list, the rail, the spike, the printer and its receipts.

@MainActor
enum DeskLevel {
    /// Where paper on the desktop sits: above the desktop icons, below every app's windows. While Peek is up it's in front
    /// of them all, and so is a note made meanwhile.
    static var paper: NSWindow.Level { Peek.shared.up ? Peek.front : behind }

    /// `--desk-level N` (N layers above the icons) is for trying other levels with sample data.
    static let behind: NSWindow.Level = {
        let icons = Int(CGWindowLevelForKey(.desktopIconWindow))
        return NSWindow.Level(rawValue: icons + (Demo.argument("--desk-level").flatMap(Int.init) ?? 1))
    }()
}

/// A window for paper on the desktop. It can take typing without bringing the whole app forward.
final class NotePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// The empty room around what it shows, for shadows and swinging.
    var room = NSEdgeInsets()
    /// What the paper on it moves it by.
    weak var handle: WindowRef?

    /// It won't be used again. What was on it may go on listening for a while, so that loses hold of it as well, or it
    /// could bring the window back.
    func discard() {
        orderOut(nil)
        handle?.window = nil
    }

    /// Where its paper is on the screen.
    var paper: NSRect {
        NSRect(x: frame.minX + room.left, y: frame.minY + room.bottom,
               width: max(0, frame.width - room.left - room.right), height: max(0, frame.height - room.top - room.bottom))
    }

    /// Every panel there is. (Notes go up while Listy is still opening, before the app can be asked for its windows.)
    static var all: [NotePanel] { made.allObjects }
    private static let made = NSHashTable<NotePanel>.weakObjects()

    override init(contentRect: NSRect, styleMask style: NSWindow.StyleMask, backing: NSWindow.BackingStoreType, defer flag: Bool) {
        super.init(contentRect: contentRect, styleMask: style, backing: backing, defer: flag)
        // The names of its symbols come up while another app is in front too, which is nearly always.
        allowsToolTipsWhenApplicationIsInactive = true
        // Hiding Listy (⌘H) puts its window away, not your desktop's paper.
        canHide = false
        Self.made.add(self)
    }

    // MARK: In front of everything, and back

    /// The level it was given. While Peek is up it's in front of everything instead, and it comes back to this after.
    private var own = NSWindow.Level.normal
    /// Whether Peek is what's holding it up.
    private var lifted: Bool { Peek.shared.up && own.rawValue < Peek.front.rawValue }
    /// Whether it's in front because a menu of Listy's said "New Note".
    private var inHand = false
    private var place: NSWindow.Level { lifted ? Peek.front : inHand ? .floating : own }

    /// You're about to write on it, from a menu. Until you're done it's in front of Listy's own window: it hung behind that, and
    /// you typed on paper you couldn't see.
    func write() {
        inHand = true
        super.level = place
        orderFrontRegardless()
        makeKey()
    }

    /// You're done: it hangs where it belongs, and the window you came from has the keyboard again.
    func wrote() {
        guard inHand else { return }
        inHand = false
        super.level = place
        guard isKeyWindow, NSApp.isActive, !Peek.shared.up, let main = OwnWindows.shared.main, main.isVisible else { return }
        (main.attachedSheet ?? main).makeKey()
    }

    override var level: NSWindow.Level {
        get { super.level }
        set {
            // (While Peek is up, "on the desktop" and "in front of everything" are the same level.)
            own = newValue == Peek.front ? DeskLevel.behind : newValue
            super.level = place
        }
    }

    /// Peek went up or down: to the front of everything, or back where it belongs.
    func follow() {
        super.level = place
        // (Over a full-screen app too, and beside whatever Stage Manager has out.)
        if Peek.shared.up {
            collectionBehavior.insert(.canJoinAllApplications)
        } else {
            collectionBehavior.remove(.canJoinAllApplications)
        }
        if isVisible { self.orderFrontRegardless() }
    }

    /// Where the mouse went down in it, while it's down, and where the window was then.
    fileprivate var press: (at: NSPoint, frame: NSRect)?

    /// Esc puts everything back, once you've finished writing.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown { press = (convertPoint(toScreen: event.locationInWindow), frame) }
        defer { if event.type == .leftMouseUp { press = nil } }
        if event.type == .keyDown, event.keyCode == 53, lifted, !(firstResponder is NSText) {
            Peek.shared.drop()
        } else {
            super.sendEvent(event)
        }
    }

    // MARK: Free spots

    /// Where Listy's paper already is on your desktop, so a new note starts on a free spot.
    static func taken(except skip: NSWindow? = nil) -> [NSRect] {
        all.filter { $0.isVisible && $0 !== skip }.map(\.paper)
    }

    /// Whether paper here would cover some that's already up. (Notes put up by hand overlap a little at the edges.)
    static func covers(_ paper: NSRect, _ taken: [NSRect]) -> Bool {
        let core = paper.insetBy(dx: 33, dy: 33)
        return taken.contains { $0.insetBy(dx: 33, dy: 33).intersects(core) }
    }
}

extension NSWindow {
    /// Where on the screen you've just taken hold of this paper, if it hasn't moved since. A busy Mac tells Listy late that
    /// you're dragging, when the pointer is already further on. Carried from there, the paper would trail behind your hand.
    var tookHold: NSPoint? {
        guard let press = (self as? NotePanel)?.press, press.frame == frame else { return nil }
        return press.at
    }
}
