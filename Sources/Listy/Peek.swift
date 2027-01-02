import SwiftUI
import AppKit
import Combine
import Carbon.HIToolbox

// Your paper lies on the desktop, behind the windows you work in. One press of the shortcut (or a click on the small paper
// tab at the screen's edge) brings all of it in front of everything, with a line to type a new task on. Press it again, or
// click anywhere else, and it goes back. Listy never becomes the active app for it, so your own app stays where it was.

// MARK: - The shortcut

/// The keys that bring your notes and rail in front of everything.
enum PeekKey: String, Codable, CaseIterable, Identifiable {
    /// Control-Option-Space.
    case space
    /// Control-Option-L.
    case letter
    /// Shift-Option-Space.
    case shiftSpace
    case off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .space: return "\u{2303}\u{2325}Space"
        case .letter: return "\u{2303}\u{2325}L"
        case .shiftSpace: return "\u{21E7}\u{2325}Space"
        case .off: return "None"
        }
    }
}

/// A key and what's held down with it, by macOS's own numbers.
struct KeyCombo: Hashable {
    let key: Int
    let modifiers: Int
}

extension PeekKey {
    var combo: KeyCombo? {
        switch self {
        case .space: return KeyCombo(key: kVK_Space, modifiers: controlKey | optionKey)
        case .letter: return KeyCombo(key: kVK_ANSI_L, modifiers: controlKey | optionKey)
        case .shiftSpace: return KeyCombo(key: kVK_Space, modifiers: shiftKey | optionKey)
        case .off: return nil
        }
    }

    /// The keys to try, best first: yours, then the others in turn. Keys that already do something else are left out, and
    /// so is everything with Control-Option while VoiceOver is on (those are its own keys).
    static func usable(_ wanted: PeekKey, taken: Set<KeyCombo>, voiceOver: Bool) -> [PeekKey] {
        guard wanted != .off, let first = allCases.firstIndex(of: wanted) else { return [] }
        let inTurn: [PeekKey] = Array(allCases[first...]) + Array(allCases[..<first])
        return inTurn.filter { key in
            guard let combo = key.combo, !taken.contains(combo) else { return false }
            return !voiceOver || combo.modifiers != controlKey | optionKey
        }
    }
}

/// "LSTY": how Listy knows its own keys.
private let hotKeyMark: OSType = 0x4C53_5459

/// macOS calls this (on the main thread) when they're pressed.
private func hotKeyPressed(_ call: EventHandlerCallRef?, _ event: EventRef?, _ data: UnsafeMutableRawPointer?) -> OSStatus {
    guard let event else { return OSStatus(eventNotHandledErr) }
    var id = EventHotKeyID()
    let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                   MemoryLayout<EventHotKeyID>.size, nil, &id)
    guard status == noErr, id.signature == hotKeyMark else { return OSStatus(eventNotHandledErr) }
    MainActor.assumeIsolated { Peek.shared.toggle() }
    return noErr
}

/// Keys that work whichever app you're in. (macOS's own way, which needs no permission and sees no other key.)
@MainActor
private enum HotKey {
    private static var held: EventHotKeyRef?
    private static var handler: EventHandlerRef?

    /// What macOS's own shortcuts use, the ones that are switched on.
    static var taken: Set<KeyCombo> {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let all = list?.takeRetainedValue() as? [[String: Any]] else { return [] }
        let modifiers = controlKey | optionKey | shiftKey | cmdKey
        let combos: [KeyCombo] = all.compactMap { one -> KeyCombo? in
            guard (one[kHISymbolicHotKeyEnabled] as? Bool) == true,
                  let key = one[kHISymbolicHotKeyCode] as? Int,
                  let with = one[kHISymbolicHotKeyModifiers] as? Int else { return nil }
            return KeyCombo(key: key, modifiers: with & modifiers)
        }
        return Set(combos)
    }

    /// Answers to these keys from now on, instead of the last ones. False when macOS won't have it.
    static func answer(to combo: KeyCombo) -> Bool {
        forget()
        listen()
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: hotKeyMark, id: 1)
        let status = RegisterEventHotKey(UInt32(combo.key), UInt32(combo.modifiers), id, GetEventDispatcherTarget(), 0, &ref)
        guard status == noErr, ref != nil else { return false }
        held = ref
        return true
    }

    static func forget() {
        if let held { UnregisterEventHotKey(held) }
        held = nil
    }

    private static func listen() {
        guard handler == nil else { return }
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), hotKeyPressed, 1, &pressed, nil, &handler)
    }
}

// MARK: - Which tasks the quick bar lists

/// What's next, and what you're typing about. No views here, so it can be tested.
enum PeekList {
    static let most = 5

    /// With nothing typed: what's due next. When there are fewer than five, the ones you missed last and then the ones
    /// with no date.
    static func next(open: [DeadlineGroup], anytime: [DeadlineGroup], now: Date, cal: Calendar, limit: Int = PeekList.most) -> [DeadlineGroup] {
        let coming = open.filter { $0.due(cal: cal) >= now }
        let late = open.filter { $0.due(cal: cal) < now }.sorted { $0.due(cal: cal) > $1.due(cal: cal) }
        return Array((coming + late + anytime).prefix(limit))
    }

    /// While you type: the tasks those words are about, in the order they came. Every word has to start a word of a task's
    /// title, class or kind, or (from three letters on) be somewhere in one: "acct" finds FDNACCT.
    static func matching(_ text: String, in tasks: [DeadlineGroup], stations: [StationDef], limit: Int = PeekList.most) -> [DeadlineGroup] {
        let asked = words(text)
        guard !asked.isEmpty else { return [] }
        let found = tasks.filter { g in
            let kind = Stations.station(for: g, in: stations).name
            let own = words([g.title, g.course ?? "", g.kind, kind].joined(separator: " "))
            return asked.allSatisfy { a in own.contains { $0.hasPrefix(a) || (a.count >= 3 && $0.contains(a)) } }
        }
        return Array(found.prefix(limit))
    }

    /// What a typed line is about, without its day and time: "quiz acct fri 3pm" is about "quiz acct".
    static func subject(_ text: String, now: Date, cal: Calendar, stations: [StationDef], courses: [String]) -> String {
        guard let t = NewTask.task(text, now: now, cal: cal, stations: stations, courses: courses) else { return "" }
        return [t.course ?? "", t.title].joined(separator: " ").trimmed
    }

    static func words(_ s: String) -> [String] {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }

    /// The row after Down (1) or Up (-1). Nil is the line itself, above the first one.
    static func step(_ from: Int?, by way: Int, of count: Int) -> Int? {
        guard count > 0 else { return nil }
        let to = (from ?? -1) + way
        return to < 0 ? nil : min(to, count - 1)
    }
}

// MARK: - Bringing it all in front

/// Brings your notes and rail in front of everything, and puts them back.
@MainActor
final class Peek: ObservableObject {
    static let shared = Peek()
    /// How high your paper goes: in front of every app, the Dock and the menu bar, but behind menus and names.
    static let front = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 3)

    /// Whether your paper is in front of everything right now.
    @Published private(set) var up = false
    /// The keys that do it right now. (Not always the ones you picked: macOS may be using those already.)
    @Published private(set) var shortcut: PeekKey = .off

    private let line = PeekLine()
    private var store: ConfigStore?
    private var kitchen: Kitchen?
    private var wrap: (AnyView) -> AnyView = { $0 }
    private var watch: Set<AnyCancellable> = []
    /// What's only watched while it's up.
    private var guards: Set<AnyCancellable> = []
    private var dims: [NSPanel] = []
    private var bar: PeekPanel?
    private var tab: EdgeTab?
    /// The app you were in, and Listy's own window with the keyboard, if you were in that.
    private var over: pid_t?
    private weak var before: NSWindow?
    private var raised = Date.distantPast
    private var dropped = Date.distantPast
    /// Still coming up. The menu it was picked from may be closing, and pass the keyboard around while it does.
    private var opening: Bool { Date().timeIntervalSince(raised) < 0.6 }
    /// Listy's last window was closed right before this came up. macOS then puts the app behind it in front, on a busy Mac a
    /// second or two later, and that isn't you going somewhere else.
    private var passedOn: Bool {
        over == ProcessInfo.processInfo.processIdentifier && Date().timeIntervalSince(raised) < 3
            && NSApp?.windows.contains(where: { $0.isVisible && $0.level == .normal }) != true
    }

    // MARK: Starting and stopping

    /// Listy is open to you: the shortcut works and the tab is out. `wrap` adds the app's shared data to each view.
    func start(store: ConfigStore, kitchen: Kitchen, wrap: @escaping (AnyView) -> AnyView) {
        guard self.store == nil else { return }
        self.store = store
        self.kitchen = kitchen
        self.wrap = wrap
        // (All of this comes a moment later, because the app itself may not be there yet.)
        store.$config.map(\.peekKey).removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.pickKeys() }
            .store(in: &watch)
        store.$config.map(\.peekTab).removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] on in self?.showTab(on) }
            .store(in: &watch)
        // VoiceOver has keys of its own.
        NSWorkspace.shared.publisher(for: \.isVoiceOverEnabled).removeDuplicates().dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.pickKeys() }
            .store(in: &watch)
        // With a second keyboard language, macOS takes Control-Option-Space to switch between them.
        DistributedNotificationCenter.default().publisher(for: Notification.Name(kTISNotifyEnabledKeyboardInputSourcesChanged as String))
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.pickKeys() }
            .store(in: &watch)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.screensChanged() }
            .store(in: &watch)
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                self?.switched(to: app?.processIdentifier)
            }
            .store(in: &watch)
        workspace.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.switchedSpace() }
            .store(in: &watch)
        if Demo.isOn { demo() }
    }

    /// Someone signed out: nothing of it is left, whatever was going on.
    func stop() {
        drop()
        watch = []
        HotKey.forget()
        shortcut = .off
        tab?.close()
        tab = nil
        store = nil
        kitchen = nil
    }

    /// Finds keys that are free and answers to those.
    private func pickKeys() {
        guard let store else { return }
        HotKey.forget()
        let free = PeekKey.usable(store.config.peekKey, taken: HotKey.taken, voiceOver: NSWorkspace.shared.isVoiceOverEnabled)
        let found: PeekKey = free.first { key in key.combo.map { HotKey.answer(to: $0) } ?? false } ?? .off
        if shortcut != found { shortcut = found }
        Demo.log("peek shortcut \(found.rawValue)")
    }

    private func showTab(_ on: Bool) {
        if on, tab == nil {
            let t = EdgeTab()
            tab = t
            t.open(wrap(AnyView(EdgeTabView(tab: t))))
        } else if !on {
            tab?.close()
            tab = nil
        }
    }

    // MARK: Up and down

    func toggle() { up ? drop() : raise() }

    /// Everything in front: your paper where it lies, the rest dimmed behind it, and the quick bar with the keyboard.
    /// `typing` is for a new task: the line gets the keyboard even when it's all up already.
    func raise(typing: Bool = false) {
        // (Not over a question Listy is waiting on: nothing else would answer to a click.)
        guard store != nil, NSApp?.modalWindow == nil else { return }
        guard !up else {
            if typing { bar?.makeKey() }
            return
        }
        before = NSApp?.isActive == true ? NSApp?.keyWindow : nil
        over = NSWorkspace.shared.frontmostApplication?.processIdentifier
        raised = Date()
        // What you were typing is still there if you only looked away.
        if raised.timeIntervalSince(dropped) > 60 { line.text = "" }
        line.picked = nil
        up = true
        tab?.tuck()
        dims = NSScreen.screens.map { dim($0) }
        for p in Self.paper() { p.follow() }
        openBar()
        keepWatch()
        Demo.log("peek up")
    }

    /// Everything back behind your windows, and the keyboard back to your app.
    func drop(_ why: String = "") {
        guard up else { return }
        up = false
        dropped = Date()
        guards = []
        TaskCard.shared.close()
        // (What you were writing on a note is kept when something else gets the keyboard.)
        if NotePanel.all.contains(where: { $0.isKeyWindow }) { bar?.makeKey() }
        bar?.orderOut(nil)
        bar = nil
        for p in Self.paper() { p.follow() }
        for d in dims {
            Self.fade(d, to: 0)
            runAfter(0.17) { d.orderOut(nil) }
        }
        dims = []
        if NSApp?.isActive == true, let before, before.isVisible { before.makeKey() }
        before = nil
        tab?.mind()
        Demo.log("peek down " + why)
    }

    /// Every piece of paper that's out, the one at the back first, so they go on lying over each other the same way.
    private static func paper() -> [NotePanel] {
        let order: [Int] = (NSWindow.windowNumbers(options: []) ?? []).map { $0.intValue }
        func depth(_ p: NotePanel) -> Int { order.firstIndex(of: p.windowNumber) ?? order.count }
        return NotePanel.all.filter { $0.isVisible }.sorted { depth($0) > depth($1) }
    }

    /// The screen a point is on. (A pointer pushed against an edge is a hair outside.)
    static func screen(at p: NSPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.insetBy(dx: -1, dy: -1).contains(p) } ?? NSScreen.screens.first
    }

    // MARK: Its windows

    /// What all of Peek's windows are: see-through, on every space, and there whichever app you're in.
    static func dress(_ p: NSPanel, level: NSWindow.Level, title: String) {
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.canHide = false
        p.isReleasedWhenClosed = false
        p.animationBehavior = .none
        p.allowsToolTipsWhenApplicationIsInactive = true
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary, .canJoinAllApplications]
        p.level = level
        p.title = title
    }

    static func fade(_ p: NSWindow, to alpha: CGFloat) {
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.15
            p.animator().alphaValue = alpha
        }
    }

    /// Everything else on a screen, dimmed. A click on it puts it all back.
    private func dim(_ screen: NSScreen) -> NSPanel {
        let p = QuietPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        Self.dress(p, level: NSWindow.Level(rawValue: Self.front.rawValue - 1), title: "Listy: behind the paper")
        p.backgroundColor = NSColor.black.withAlphaComponent(0.3)
        p.contentView = DimView()
        p.alphaValue = 0
        p.orderFrontRegardless()
        Self.fade(p, to: 1)
        return p
    }

    private func openBar() {
        guard let screen = Self.screen(at: NSEvent.mouseLocation) else { return }
        let frame = BarLayout.frame(screen: screen.frame, visible: screen.visibleFrame, notch: screen.safeAreaInsets.top,
                                    paper: Self.paper().map(\.paper))
        let p = PeekPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // (Above the paper, so a note that hangs there never covers the line.)
        Self.dress(p, level: NSWindow.Level(rawValue: Self.front.rawValue + 1), title: "Listy quick bar")
        p.onKey = { [weak self] event in self?.pressed(event) ?? false }
        p.contentView = DeskHosting(rootView: wrap(AnyView(PeekBar(line: line))))
        bar = p
        p.orderFrontRegardless()
        p.makeKey()
    }

    // MARK: While it's up

    private func keepWatch() {
        let center = NotificationCenter.default
        center.publisher(for: NSWindow.didResignKeyNotification)
            .sink { [weak self] note in self?.lostKeyboard(note.object as? NSWindow) }
            .store(in: &guards)
        center.publisher(for: NSWindow.didBecomeKeyNotification)
            .sink { [weak self] note in
                if let w = note.object as? NSWindow { self?.gotKeyboard(w) }
            }
            .store(in: &guards)
    }

    /// The line gets the keyboard back when what had it is gone (an Undo slip, a task's card).
    private func lostKeyboard(_ w: NSWindow?) {
        runAfter(0.1) { [weak self, weak w] in
            guard let self, self.up, let bar = self.bar, NSApp?.windows.contains(where: { $0.isKeyWindow }) != true else { return }
            if self.opening || (w !== bar && w?.isVisible != true) { bar.makeKey() }
        }
    }

    private func gotKeyboard(_ w: NSWindow) {
        guard up, w !== bar, w.parent == nil else { return }
        if w is NotePanel {
            // You ticked or moved something on the paper. Unless you're writing there, you can go on typing on the line.
            runAfter(0.5) { [weak self, weak w] in
                guard let self, self.up, let w, w.isKeyWindow, !(w.firstResponder is NSText), w.childWindows?.isEmpty != false else { return }
                self.bar?.makeKey()
            }
        } else if w.level.rawValue < Self.front.rawValue {
            // One of Listy's ordinary windows was opened: it's what you want to see now, and it's behind all this.
            before = w
            drop()
        }
    }

    /// Another app is in front now.
    private func switched(to app: pid_t?) {
        if up, app != over {
            if opening || passedOn { over = app } else { drop("another app") }
        }
        tab?.mind()
    }

    private func switchedSpace() {
        drop("another desktop")
        tab?.mind()
        // (Going in and out of full screen takes a moment.)
        runAfter(0.7) { [weak self] in self?.tab?.mind() }
    }

    /// A screen came, went or changed size.
    private func screensChanged() {
        drop("screens changed")
        tab?.settle()
    }

    // MARK: Keys on the quick bar

    /// Up and Down pick a task, Return opens the picked one (or puts everything back when there's nothing to add), Esc
    /// puts everything back. True when the line shouldn't see the key.
    private func pressed(_ e: NSEvent) -> Bool {
        // A word that's still being put together (Chinese, Japanese) gets every key.
        if let typing = bar?.firstResponder as? NSTextView, typing.hasMarkedText() { return false }
        guard e.modifierFlags.isDisjoint(with: [.command, .option, .control]) else { return false }
        switch Int(e.keyCode) {
        case kVK_Escape:
            drop()
        case kVK_DownArrow:
            pick(1)
        case kVK_UpArrow:
            pick(-1)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if e.isARepeat { return true }
            if let key = line.picked {
                TaskCard.shared.open(key)
            } else if line.text.trimmed.isEmpty {
                drop()
            } else {
                return false
            }
        default:
            return false
        }
        return true
    }

    /// Where the bar is on the screen, without the air around it.
    var paper: NSRect? {
        guard let f = bar?.frame else { return nil }
        let seen = BarLayout.seen
        return NSRect(x: f.midX - seen.width / 2, y: f.maxY - seen.height, width: seen.width, height: seen.height)
    }

    private func pick(_ way: Int) {
        guard let store, let kitchen else { return }
        let rows = Self.rows(line.text, kitchen: kitchen, store: store)
        let keys = rows.map { $0.taskKey }
        let at = line.picked.flatMap { keys.firstIndex(of: $0) }
        let to = PeekList.step(at, by: way, of: keys.count)
        line.picked = to.map { keys[$0] }
        if let to, let bar {
            // (The keyboard stays on the line, so VoiceOver has to be told.)
            NSAccessibility.post(element: bar, notification: .announcementRequested,
                                 userInfo: [.announcement: rows[to].title, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
    }

    /// The tasks under the line: what's next, or the ones like what you're typing.
    static func rows(_ text: String, kitchen: Kitchen, store: ConfigStore) -> [DeadlineGroup] {
        let now = Date(), cal = store.calendar
        guard !text.trimmed.isEmpty else { return PeekList.next(open: kitchen.open, anytime: kitchen.anytime, now: now, cal: cal) }
        let all = kitchen.open + kitchen.anytime
        let stations = Stations.list(store.config)
        let courses = Array(Set(all.compactMap { $0.course })).sorted()
        let subject = PeekList.subject(text, now: now, cal: cal, stations: stations, courses: courses)
        return PeekList.matching(subject, in: all, stations: stations)
    }

    // MARK: Demo

    /// `--demo-peek` brings it up by itself, `--demo-peek-text "…"` types on the line, `--demo-peek-tab` slides the tab out.
    private func demo() {
        let args = CommandLine.arguments
        let words = Demo.argument("--demo-peek-text")
        if args.contains("--demo-peek-tab") {
            runAfter(1.2) { [weak self] in self?.tab?.hold() }
        }
        guard args.contains("--demo-peek") || words != nil else { return }
        runAfter(2.5) { [weak self] in
            self?.raise()
            if let words { self?.line.text = words }
        }
    }
}

/// What's on the quick bar: the words typed so far, and the task picked with the arrow keys.
@MainActor
final class PeekLine: ObservableObject {
    @Published var text = "" {
        didSet { if text != oldValue { picked = nil } }
    }
    @Published var picked: String?
}

// MARK: - Its windows

/// The quick bar's window. It takes the keyboard without making Listy the active app.
private final class PeekPanel: NSPanel {
    /// Sees every key before the line does. True when that's all there is to it.
    var onKey: (NSEvent) -> Bool = { _ in false }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, onKey(event) { return }
        super.sendEvent(event)
    }
}

/// A window that never takes the keyboard.
private final class QuietPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class DimView: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { Peek.shared.drop() }
    override func rightMouseDown(with event: NSEvent) { Peek.shared.drop() }
}

// MARK: - The quick bar

/// Where the quick bar hangs. No windows here, so it can be tested.
enum BarLayout {
    static let ticket: CGFloat = 560
    /// Room around the ticket for the rail's ends and its shadow, and below it for the longest list.
    static let window = CGSize(width: 680, height: 500)
    /// What you see in it: the rail with its ends, the line, and the five tasks under it.
    static let seen = CGSize(width: ticket + 44, height: 330)

    /// In the middle near the top of the screen, just under the menu bar (or the camera, over a full-screen app). The
    /// `paper` is what you came to see, so when some hangs there the bar goes to the nearest place that's clear of it.
    static func frame(screen: CGRect, visible: CGRect, notch: CGFloat, paper: [CGRect] = []) -> CGRect {
        let top = min(visible.maxY, screen.maxY - notch) - 12
        let usual = CGRect(x: screen.midX - seen.width / 2, y: top - seen.height, width: seen.width, height: seen.height)
        let spot = clear(usual, on: visible, of: paper)
        let size = CGSize(width: min(window.width, screen.width), height: min(window.height, spot.maxY - screen.minY))
        return CGRect(x: spot.midX - size.width / 2, y: spot.maxY - size.height, width: size.width, height: size.height)
    }

    /// The usual place, or the nearest one beside or below it that covers none of the paper. With paper everywhere, the
    /// one that covers the least of it.
    static func clear(_ usual: CGRect, on screen: CGRect, of paper: [CGRect]) -> CGRect {
        let step: CGFloat = 20
        // (With a little air around it.)
        let paper = paper.map { $0.insetBy(dx: -8, dy: -8) }
        func covers(_ r: CGRect) -> CGFloat {
            paper.reduce(0) { sum, p in
                let both = p.intersection(r)
                return both.isNull ? sum : sum + both.width * both.height
            }
        }
        var best = usual
        var least = covers(usual)
        guard least > 0 else { return usual }
        var far = CGFloat.zero
        let across = Int(max(0, usual.minX - screen.minX) / step)
        let down = Int(max(0, usual.minY - screen.minY) / step)
        for y in 0...down {
            for x in -across...across {
                let by = CGSize(width: CGFloat(x) * step, height: CGFloat(-y) * step)
                let spot = usual.offsetBy(dx: by.width, dy: by.height)
                let c = covers(spot), d = hypot(by.width, by.height)
                if c < least || (c == least && d < far) {
                    best = spot
                    least = c
                    far = d
                }
            }
        }
        return best
    }
}

/// A ticket on a short piece of rail: a line to type a new task on, and what's next (or what's like it) under that.
struct PeekBar: View {
    @ObservedObject var line: PeekLine
    @EnvironmentObject var kitchen: Kitchen
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var completions: CompletionStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.railLook) private var look
    @State private var here = false
    @StateObject private var ticks = TickedLines()

    var body: some View {
        let rows = Peek.rows(line.text, kitchen: kitchen, store: store)
        HungPaper(clips: 96, under: 22) { ticket(rows) }
        .frame(width: BarLayout.ticket + 44)
        .opacity(here ? 1 : 0)
        .offset(y: here || reduceMotion ? 0 : -16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { withAnimation(.easeOut(duration: 0.18)) { here = true } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Quick bar")
    }

    private func ticket(_ rows: [DeadlineGroup]) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            QuickLine(autofocus: true, words: $line.text, size: 17)
            // (In a room the line you write on is enough.)
            if look.room == nil, !rows.isEmpty || line.text.trimmed.isEmpty { TicketRule() }
            if !rows.isEmpty {
                list(rows)
            } else if line.text.trimmed.isEmpty {
                PeekNothing()
            }
        }
        .padding(EdgeInsets(top: 24, leading: 20, bottom: 24, trailing: 20))
        .frame(width: BarLayout.ticket, alignment: .topLeading)
        .background(TicketPaper(seed: 23))
        .padding(.top, -4)
        // Printed paper is light in Dark Mode too.
        .environment(\.colorScheme, .light)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: rows.map { $0.id })
    }

    private func list(_ rows: [DeadlineGroup]) -> some View {
        VStack(spacing: 1) {
            ForEach(rows) { g in
                PeekRow(group: g, picked: line.picked == g.taskKey) { ticks.tick(g) { done($0) } }
                    .tickable(g, ticks)
                    .transition(.opacity)
            }
        }
        // (The boxes line up with the plus above them.)
        .padding(.horizontal, -4)
    }

    private func done(_ ticked: [DeadlineGroup]) {
        AppModel.shared.finish(TaskFind.still(ticked, engine: engine, completions: completions), list: Peek.shared.paper)
    }
}

/// Nothing at all to do, or why your tasks aren't here.
private struct PeekNothing: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @Environment(\.railLook) private var look

    var body: some View {
        let style = look.ticket
        let why = EmptyReason.now(engine: engine, store: store)
        if why == .clear {
            HStack(spacing: 8) {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(style.pen)
                Text("Kitchen's clean. Nothing cooking.").font(style.font(12))
            }
            .foregroundStyle(style.print)
            .padding(.vertical, 4)
        } else {
            PaperWhy(why: why)
        }
    }
}

/// One task on the quick bar: a box to tick, what it is, and how long there is.
private struct PeekRow: View {
    let group: DeadlineGroup
    /// Picked with the arrow keys.
    let picked: Bool
    let onDone: () -> Void
    @EnvironmentObject var store: ConfigStore
    @State private var hovering = false
    @Environment(\.railLook) private var look
    private var style: TicketStyle { look.ticket }

    var body: some View {
        let shade: Double = picked ? 0.1 : (hovering ? 0.05 : 0)
        HStack(spacing: 2) {
            HandCheckButton(ink: style.print, tickInk: style.pen, size: 17, help: "Done", action: onDone)
            Button { TaskCard.shared.open(group.taskKey) } label: { words }
                .buttonStyle(.plain)
                .help(group.title)
                .accessibilityAddTraits(picked ? .isSelected : [])
        }
        .padding(.trailing, 8)
        .background(style.print.opacity(shade), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
    }

    private var words: some View {
        let now = Date()
        let due = group.due(cal: store.calendar)
        let station = Rail.station(group, Stations.list(store.config))
        let countdown: String = group.undated ? "Anytime" : Countdown.text(to: due, now: now)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(group.title)
                    .font(style.font(13, weight: .semibold))
                    .lineLimit(1)
                    .crossedWhenTicked()
                HStack(spacing: 6) {
                    if style.room == nil {
                        Text(station.name.uppercased())
                            .font(.receipt(9.5, weight: .bold))
                            .padding(.horizontal, 3)
                            .background(HighlighterShape().fill(station.marker))
                    } else {
                        Text(station.name).font(style.font(10, weight: .bold))
                    }
                    if let course = group.course { Text(course).font(style.font(10)).opacity(style.faint(0.66)) }
                }
                .lineLimit(1)
            }
            Spacer(minLength: 0)
            Text(style.room == nil ? countdown.uppercased() : countdown)
                .font(style.font(10.5, weight: .bold))
                .foregroundStyle(style.countdown(due: due, undated: group.undated, now: now))
                .fixedSize()
        }
        .foregroundStyle(style.print)
        .frame(height: 40)
        .contentShape(Rectangle())
    }
}

// MARK: - Where the tab sits

/// Which edge the paper tab sticks out of, and how far down it.
struct TabSpot: Codable, Equatable {
    enum Side: String, Codable { case left, right }
    var side: Side = .right
    /// 0 at the top, 1 at the bottom.
    var down: Double = 0.33
    /// The name of the screen it's on (nil: the one with the menu bar).
    var screen: String?
}

/// The sums behind the tab. No windows here, so it can be tested.
enum TabLayout {
    /// The slip of paper, slid all the way out.
    static let slip = CGSize(width: 210, height: 58)
    /// How much of it shows by itself, and how much of the edge answers to the pointer.
    static let shows: CGFloat = 14
    static let catches: CGFloat = 26
    /// Room around the slip, for its shadow. On the side of the edge it's past the screen, and nothing is drawn there.
    static let room = CGSize(width: 20, height: 28)
    static let window = CGSize(width: 250, height: 114)

    /// A third of the way down the right edge (or the left one, when the Dock is on the right).
    static func usual(screen: CGRect, visible: CGRect) -> TabSpot {
        TabSpot(side: visible.maxX < screen.maxX - 1 ? .left : .right)
    }

    /// The tab's window for a spot, on this part of the screen (without the menu bar and the Dock).
    static func frame(_ spot: TabSpot, on screen: CGRect) -> CGRect {
        let x: CGFloat = spot.side == .right ? screen.maxX + room.width - window.width : screen.minX - room.width
        let travel: CGFloat = max(0, screen.height - window.height)
        let down = CGFloat(min(1, max(0, spot.down)))
        // (On a whole point: between two of them macOS makes the window bigger, and its edges blur.)
        let y: CGFloat = (screen.maxY - window.height - travel * down).rounded()
        return CGRect(x: x, y: y, width: window.width, height: window.height)
    }

    /// Where it lands when you let go of it: at the nearer edge, as far down as you dropped it.
    static func landing(_ window: CGRect, on screen: CGRect, name: String?) -> TabSpot {
        let travel: CGFloat = max(1, screen.height - window.height)
        let down: CGFloat = min(1, max(0, (screen.maxY - window.maxY) / travel))
        return TabSpot(side: window.midX < screen.midX ? .left : .right, down: Double(down), screen: name)
    }

    /// The part of its window that answers to the pointer: the slip, or the little that shows of it.
    static func hot(out: Bool, side: TabSpot.Side) -> CGRect {
        let wide: CGFloat = out ? slip.width : catches
        let x: CGFloat = side == .right ? window.width - room.width - wide : room.width
        return CGRect(x: x, y: room.height - 4, width: wide, height: slip.height + 8)
    }

    /// Whether a window covers the whole of a screen, menu bar and all: a film, a slideshow, a game. (`notch` is the strip
    /// beside the camera, which it may leave free.)
    static func fills(_ window: CGRect, _ screen: CGRect, notch: CGFloat) -> Bool {
        window.minX <= screen.minX + 1 && window.maxX >= screen.maxX - 1
            && window.minY <= screen.minY + 1 && window.maxY >= screen.maxY - notch - 1
    }
}

// MARK: - The tab at the screen's edge

/// A corner of paper sticking out of the edge of the screen. Point at it and it slides out with the next task; click it and
/// everything comes in front.
@MainActor
final class EdgeTab: ObservableObject {
    /// Slid out, because you're pointing at it.
    @Published private(set) var out = false
    /// In your hand, on its way to another place.
    @Published private(set) var held = false
    @Published private(set) var side: TabSpot.Side = .right

    private static let key = "peekTabSpot"
    private var spot = TabSpot()
    private var panel: NSPanel?
    private let catcher = TabCatcher()
    private var look: Timer?
    private var start: (mouse: NSPoint, origin: NSPoint)?
    /// The demo keeps it out, for a picture.
    private var kept = false

    func open(_ view: AnyView) {
        guard let screen = NSScreen.screens.first else { return }
        let usual = TabLayout.usual(screen: screen.frame, visible: screen.visibleFrame)
        spot = Self.saved() ?? usual
        side = spot.side
        let p = QuietPanel(contentRect: TabLayout.frame(spot, on: place(screen)), styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        Peek.dress(p, level: .floating, title: "Listy tab")
        // (On every space, but not over a full-screen app.)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        let host = DeskHosting(rootView: view)
        host.frame = CGRect(origin: .zero, size: TabLayout.window)
        host.autoresizingMask = [.width, .height]
        catcher.frame = host.frame
        catcher.addSubview(host)
        catcher.onPoint = { [weak self] in self?.pointed() }
        catcher.hot = TabLayout.hot(out: false, side: side)
        p.contentView = catcher
        p.orderFrontRegardless()
        panel = p
        mind()
        Demo.log("peek tab shown")
    }

    func close() {
        look?.invalidate()
        look = nil
        panel?.orderOut(nil)
        panel = nil
        for v in catcher.subviews { v.removeFromSuperview() }
    }

    // MARK: Out and in

    private func pointed() {
        // (Not when the pointer only passes by.)
        runAfter(0.06) { [weak self] in
            guard let self, !Peek.shared.up, self.isPointedAt else { return }
            self.slide(true)
        }
    }

    private var isPointedAt: Bool {
        guard let panel else { return false }
        let hot = TabLayout.hot(out: out, side: side).offsetBy(dx: panel.frame.minX, dy: panel.frame.minY)
        return hot.insetBy(dx: -3, dy: -3).contains(NSEvent.mouseLocation)
    }

    private func slide(_ to: Bool) {
        guard out != to else { return }
        out = to
        catcher.hot = TabLayout.hot(out: to, side: side)
        look?.invalidate()
        look = nil
        guard to else { return }
        // It goes back in once you point somewhere else. (Looked at only while it's out.)
        let t = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.held, !self.kept, !self.isPointedAt else { return }
                self.slide(false)
            }
        }
        t.tolerance = 0.04
        RunLoop.main.add(t, forMode: .default)
        look = t
        Demo.log("peek tab out")
    }

    func tuck() {
        if !kept { slide(false) }
    }

    /// Demo pictures: out, and it stays out.
    func hold() {
        kept = true
        slide(true)
    }

    // MARK: Moving it

    /// It follows your pointer exactly.
    func carry() {
        guard let panel else { return }
        let mouse = NSEvent.mouseLocation
        if start == nil {
            start = (mouse, panel.frame.origin)
            held = true
            slide(true)
            Sounds.play(.peel)
        }
        if let s = start {
            panel.setFrameOrigin(NSPoint(x: s.origin.x + mouse.x - s.mouse.x, y: s.origin.y + mouse.y - s.mouse.y))
        }
    }

    /// Let go: it sticks to the nearer edge of the screen you're on, and stays there.
    func putDown() {
        guard held, let panel else { return }
        held = false
        start = nil
        guard let screen = Peek.screen(at: NSEvent.mouseLocation) else { return }
        spot = TabLayout.landing(panel.frame, on: screen.visibleFrame, name: screen.localizedName)
        side = spot.side
        catcher.hot = TabLayout.hot(out: out, side: side)
        if !Demo.isOn, let data = try? JSONEncoder().encode(spot) { UserDefaults.standard.set(data, forKey: Self.key) }
        move(panel, to: TabLayout.frame(spot, on: screen.visibleFrame))
        Sounds.play(.stick)
        Demo.log("dropped peek tab")
    }

    private func move(_ panel: NSPanel, to frame: CGRect) {
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.setFrame(frame, display: true)
            return
        }
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.18
            c.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(frame, display: true)
        }
    }

    private static func saved() -> TabSpot? {
        guard !Demo.isOn, let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(TabSpot.self, from: data)
    }

    /// The screen it belongs on, or the one with the menu bar while that isn't there.
    private var screen: NSScreen? {
        NSScreen.screens.first { $0.localizedName == spot.screen } ?? NSScreen.screens.first
    }

    private func place(_ usual: NSScreen) -> CGRect { (screen ?? usual).visibleFrame }

    /// Back at its place after the screens changed.
    func settle() {
        guard let panel, let screen, !held else { return }
        panel.setFrame(TabLayout.frame(spot, on: screen.visibleFrame), display: true)
        mind()
    }

    // MARK: Out of the way

    /// It's gone while an app fills the screen it's on.
    func mind() {
        guard let panel, let screen else { return }
        let hidden = Self.isFilled(screen)
        if hidden, panel.isVisible {
            tuck()
            panel.orderOut(nil)
        } else if !hidden, !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }

    /// Whether the app in front on this screen fills all of it. (macOS keeps the tab out of real full-screen spaces by
    /// itself; this is for slideshows, films and games that only cover the screen.)
    private static func isFilled(_ screen: NSScreen) -> Bool {
        let all = screen.frame, notch = screen.safeAreaInsets.top
        // (When the menu bar hides itself any big window reaches the top, so that would say nothing.)
        guard screen.visibleFrame.maxY < all.maxY - notch - 1,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return false }
        let top = Double(NSScreen.screens.first?.frame.maxY ?? all.maxY)
        var front: Int?
        for w in list where (w[kCGWindowLayer as String] as? Int) == 0 {
            guard let app = w[kCGWindowOwnerPID as String] as? Int, let b = w[kCGWindowBounds as String] as? [String: Double],
                  let x = b["X"], let y = b["Y"], let width = b["Width"], let height = b["Height"], width > 80, height > 40 else { continue }
            let r = CGRect(x: x, y: top - y - height, width: width, height: height)
            guard r.intersects(all.insetBy(dx: 12, dy: 12)) else { continue }
            // They come front to back, so the first one's app is the one in front.
            if front == nil { front = app }
            if app == front, TabLayout.fills(r, all, notch: notch) { return true }
        }
        return false
    }
}

/// Knows when the pointer is over the part of the tab that shows, whichever app you're in.
private final class TabCatcher: NSView {
    var onPoint: () -> Void = {}
    var hot = CGRect.zero {
        didSet { if hot != oldValue { updateTrackingAreas() } }
    }
    private var area: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { self.removeTrackingArea(area) }
        let a = NSTrackingArea(rect: hot, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        self.addTrackingArea(a)
        area = a
    }

    override func mouseEntered(with event: NSEvent) { onPoint() }
}

/// The tab: a slip of paper, most of it past the edge of the screen until you point at it.
struct EdgeTabView: View {
    @ObservedObject var tab: EdgeTab
    @EnvironmentObject var kitchen: Kitchen
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var engine: SyncEngine
    @ObservedObject private var peek = Peek.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Whether the mouse is down on it. (It goes back to false even if the drag is cut short.)
    @GestureState private var dragging = false

    var body: some View {
        let right = tab.side == .right
        let next = PeekList.next(open: kitchen.open, anytime: [], now: Date(), cal: store.calendar, limit: 1).first
        let why: EmptyReason = next == nil ? EmptyReason.now(engine: engine, store: store) : .clear
        let away: CGFloat = (TabLayout.slip.width - TabLayout.shows) * (right ? 1 : -1)
        ZStack(alignment: right ? .trailing : .leading) {
            // Easy to catch: a little wider than the paper that shows.
            Color.black.opacity(0.012)
                .frame(width: TabLayout.catches, height: TabLayout.slip.height + 8)
            TabSlip(group: next, why: why, right: right, now: Date())
                .offset(x: tab.out ? 0 : away)
                // (With Reduce Motion it fades from one to the other instead of sliding.)
                .id(reduceMotion && tab.out)
                .transition(.opacity)
        }
        .frame(width: TabLayout.slip.width, height: TabLayout.slip.height + 8, alignment: right ? .trailing : .leading)
        .contentShape(Rectangle())
        .gesture(move.exclusively(before: TapGesture().onEnded { Peek.shared.toggle() }))
        .onChange(of: dragging) { _, down in if !down { tab.putDown() } }
        .contextMenu { menu }
        .animation(.easeOut(duration: 0.18), value: tab.out)
        .padding(.horizontal, TabLayout.room.width)
        .padding(.vertical, TabLayout.room.height - 4)
        // Nothing past the screen's edge, where another screen may be.
        .mask {
            Rectangle().padding(right ? .trailing : .leading, tab.held ? 0 : TabLayout.room.width)
        }
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Listy")
        .accessibilityAction { Peek.shared.toggle() }
    }

    private var move: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .updating($dragging) { _, down, _ in down = true }
            .onChanged { _ in tab.carry() }
            .onEnded { _ in tab.putDown() }
    }

    @ViewBuilder private var menu: some View {
        let keys: String = peek.shortcut == .off ? "" : "  " + peek.shortcut.title
        Button { Peek.shared.toggle() } label: { Label("Bring everything in front" + keys, systemImage: "square.stack.3d.up") }
        Divider()
        Button { store.config.peekTab = false } label: { Label("Hide this tab", systemImage: "eye.slash") }
    }
}

/// The slip: a band in the color of the task's class (the part that shows by itself), a box to tick, what it is and how long
/// there is. The box is at the far end, so it's never under the pointer as the slip slides out.
private struct TabSlip: View {
    let group: DeadlineGroup?
    /// Why there's no task on it. (A click on the tab brings up the quick bar, and what to do about it is there.)
    let why: EmptyReason
    /// Whether it comes out of the right edge.
    let right: Bool
    let now: Date
    @EnvironmentObject var store: ConfigStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.railLook) private var look
    @Environment(\.roomLight) private var light
    private var style: TicketStyle { look.ticket }

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: right ? 7 : 0, bottomLeadingRadius: right ? 7 : 0,
                                           bottomTrailingRadius: right ? 0 : 7, topTrailingRadius: right ? 0 : 7, style: .continuous)
        HStack(spacing: 0) {
            if right { band }
            ZStack { words }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            if !right { band }
        }
        .foregroundStyle(style.print)
        .frame(width: TabLayout.slip.width, height: TabLayout.slip.height)
        .background(style.sheet(light))
        .clipShape(shape)
        .overlay(shape.stroke(Color.black.opacity(0.18), lineWidth: 0.7))
        .compositingGroup()
        .shadow(color: Color.black.opacity(0.26), radius: 1.6, y: 0.8)
        .shadow(color: Color.black.opacity(0.14), radius: 7, y: 3)
        .animation(.easeOut(duration: 0.18), value: group?.id)
    }

    /// The end that shows: its class's color, with a red dot when it's due within a day (or late). With no task, a check mark
    /// when nothing's due, or a mark that your tasks aren't here.
    private var band: some View {
        ZStack {
            Rectangle().fill(color)
            if let group {
                if group.due(cal: store.calendar).timeIntervalSince(now) < 86_400 {
                    Circle().fill(style.pen).frame(width: 6, height: 6)
                }
            } else {
                Symbol(mark).font(.system(size: 8.5, weight: .heavy)).foregroundStyle(why == .clear ? Theme.accent : style.pen)
            }
        }
        .frame(width: TabLayout.shows)
        .accessibilityHidden(true)
    }

    private var mark: String {
        switch why {
        case .clear: return "checkmark"
        case .reading: return "ellipsis"
        case .trouble: return "exclamationmark"
        }
    }

    private var color: Color {
        guard let group else { return Color(hex: 0xF1F1EE) }
        return Rail.station(group, Stations.list(store.config)).marker
    }

    @ViewBuilder private var words: some View {
        if let group {
            task(group)
                .id(group.id)
                .transition(arrival)
        } else {
            Text(why == .clear ? "Nothing due" : why.title)
                .font(style.font(12, weight: .semibold))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 6)
                .opacity(0.75)
                .transition(.opacity)
        }
    }

    /// Done: the next one slides in from the edge.
    private var arrival: AnyTransition {
        guard !reduceMotion else { return .opacity }
        let edge: Edge = right ? .trailing : .leading
        return .asymmetric(insertion: .move(edge: edge).combined(with: .opacity), removal: .opacity)
    }

    private func task(_ g: DeadlineGroup) -> some View {
        let due = g.due(cal: store.calendar)
        let words: String = Countdown.text(to: due, now: now)
        return HStack(spacing: 3) {
            if right { box(g) }
            VStack(alignment: .leading, spacing: 2) {
                Text(g.title)
                    .font(style.font(11, weight: .semibold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(style.room == nil ? words.uppercased() : words)
                    .font(style.font(9.5, weight: .bold))
                    .foregroundStyle(style.countdown(due: due, undated: false, now: now))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !right { box(g) }
        }
        .padding(.leading, right ? 3 : 10)
        .padding(.trailing, right ? 10 : 3)
        .help(g.title)
    }

    private func box(_ g: DeadlineGroup) -> some View {
        HandCheckButton(ink: style.print, tickInk: style.pen, size: 17, help: "Done") { AppModel.shared.finish(g) }
    }
}
