import AppKit
import Combine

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
    override var canBecomeKey: Bool { !KeyBack.giving }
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
        KeyBack.shared.watch()
    }

    /// You're done: it hangs where it belongs, and the window you came from has the keyboard again.
    func wrote() {
        guard inHand else { return }
        inHand = false
        super.level = place
        guard isKeyWindow, KeyBack.inFront, !Peek.shared.up, let main = OwnWindows.shared.main, main.isVisible else { return }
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
        if event.type == .leftMouseDown || event.type == .rightMouseDown { KeyBack.shared.watch() }
        // (Tab: you're going over the paper with the keys, so they stay here.)
        if event.type == .keyDown, event.keyCode == 48 { KeyBack.shared.stop() }
        defer { if event.type == .leftMouseUp { press = nil } }
        if event.type == .keyDown, event.keyCode == 53, lifted, !(firstResponder is NSText) {
            Peek.shared.drop()
        } else {
            super.sendEvent(event)
        }
    }

    /// What you're doing on it, for who gets the keyboard next.
    var busy: KeyBack.Busy {
        if firstResponder is NSText || childWindows?.isEmpty == false { return .writing }
        if let words = contentView?.firstInside(NSTextView.self), words.isEditable { return .writing }
        if let field = contentView?.firstInside(NSTextField.self), field.isEditable { return .maybe }
        return .no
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

/// You write in another app and tick something on your desktop: macOS gives the keyboard to the paper you clicked, and leaves
/// it there, so what you typed next was lost. Once you're done on the paper, the app you're in gets the keyboard back.
@MainActor
final class KeyBack {
    static let shared = KeyBack()
    /// While the keyboard goes back, no other paper may take it.
    fileprivate(set) static var giving = false

    /// Whether Listy is the app you're in. (`NSApp.isActive` says yes as soon as you click paper, whichever app is in front.)
    static var inFront: Bool { NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier }

    /// Writing (or something is open on the paper), or there's a field that may still be about to take the keyboard, or neither.
    enum Busy { case writing, maybe, no }

    private static let pause = 0.15
    private var round = 0
    private var menus = 0
    private var guards: Set<AnyCancellable> = []

    /// One clear dot. macOS gives the keyboard back to your app when a window that has it goes.
    private lazy var nothing: NSPanel = {
        let p = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 1, height: 1), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isReleasedWhenClosed = false
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.animationBehavior = .none
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        p.level = DeskLevel.behind
        p.setAccessibilityElement(false)
        return p
    }()

    private init() {
        let center = NotificationCenter.default
        center.publisher(for: NSMenu.didBeginTrackingNotification).sink { [weak self] _ in self?.menus += 1 }.store(in: &guards)
        center.publisher(for: NSMenu.didEndTrackingNotification).sink { [weak self] _ in
            guard let self else { return }
            self.menus = max(0, self.menus - 1)
        }.store(in: &guards)
    }

    /// You clicked paper, or write on it from a menu: from now on it looks whether you're done there.
    func watch() {
        Demo.log("look: clicked, menus \(menus)")
        round += 1
        look(round, still: 0, without: 0)
    }

    func stop() { round += 1 }

    /// How many looks in a row nothing may be going on, before the keyboard goes back.
    nonisolated static func patience(_ busy: Busy) -> Int? {
        switch busy {
        case .writing: nil
        case .maybe: 10
        case .no: 2
        }
    }

    private func look(_ n: Int, still: Int, without: Int) {
        runAfter(Self.pause) { [weak self] in
            self?.say()
            // (In front itself, Listy's windows pass the keyboard on among themselves. The quick bar does it on its own.)
            guard let self, n == self.round, !Self.inFront, !Peek.shared.up else { return }
            if self.menus > 0 || NSEvent.pressedMouseButtons != 0 { return self.look(n, still: 0, without: 0) }
            guard let key = NSApp.windows.first(where: { $0.isKeyWindow }) else {
                // (Between two windows none has it for a moment. Longer: your app has it.)
                if without < 6 { self.look(n, still: 0, without: without + 1) }
                return
            }
            guard let paper = key as? NotePanel, let enough = Self.patience(paper.busy) else { return self.look(n, still: 0, without: 0) }
            if still + 1 < enough { return self.look(n, still: still + 1, without: 0) }
            self.giveBack()
        }
    }

    private var said = ""
    private func say() {
        let keys = (NSApp?.windows ?? []).filter(\.isKeyWindow).map { w in "\(type(of: w)) \(w.title) busy \((w as? NotePanel).map { "\($0.busy) \(String(describing: $0.firstResponder)) kids \($0.childWindows?.map(\.title) ?? [])" } ?? "-")" }
        let now = "look: active \(NSApp?.isActive == true), front \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "-"), peek \(Peek.shared.up), menus \(menus), mouse \(NSEvent.pressedMouseButtons), key \(keys), app says \(String(describing: NSApp?.keyWindow?.title))"
        if now != said { said = now; Demo.log(now) }
    }

    private func giveBack() {
        Self.giving = true
        defer { Self.giving = false }
        nothing.orderFrontRegardless()
        nothing.makeKey()
        nothing.orderOut(nil)
        said = ""
        Demo.log("keyboard back")
        runAfter(0.1) { [weak self] in
            self?.say()
            // (It went on to another window of Listy's.)
            guard !Self.inFront, !Peek.shared.up, NSApp.windows.contains(where: \.isKeyWindow) else { return }
            NSApp.deactivate()
            Demo.log("keyboard back: asked again")
            runAfter(0.1) { self?.say() }
        }
    }

    private final class KeyPanel: NSPanel {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }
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
