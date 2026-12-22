import SwiftUI
import AppKit
import Combine

// Your tasks on your Mac's desktop (the "home screen"), behind your other windows:
// - Sticky notes: each task is a sticky note you can drag anywhere. Done crumples it onto the spike.
// - Rail: a kitchen rail with every task as a ticket. Done burns the ticket (or spikes it, if you prefer).
// - Rail + notes: school tasks on the rail, your own tasks as sticky notes.
// Everything is interactive: drag (it lifts, peels and sticks), double-click to write on it, Done, right-click for more.

// MARK: - What the desktop shows

enum DeskChoice: String, CaseIterable, Identifiable {
    case off
    case notes
    case rail
    case both

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: return "Nothing"
        case .notes: return "Sticky notes"
        case .rail: return "Rail"
        case .both: return "Rail + notes"
        }
    }

    var detail: String {
        switch self {
        case .off: return "Keep your desktop clear."
        case .notes: return "Every task is a sticky note you can move around."
        case .rail: return "Every task is an order ticket hanging on a steel rail. Done burns it."
        case .both: return "School tasks on the rail, your own tasks as sticky notes."
        }
    }

    var symbol: String {
        switch self {
        case .off: return "eye.slash"
        case .notes: return "note.text"
        case .rail: return "ticket"
        case .both: return "rectangle.split.1x2"
        }
    }
}

extension Config {
    /// The desktop as one choice: nothing, or how your tasks look there.
    var deskChoice: DeskChoice {
        get {
            guard taskNotesOnDesktop else { return .off }
            switch deskView {
            case .notes: return .notes
            case .rail: return .rail
            case .both: return .both
            }
        }
        set {
            switch newValue {
            case .off:
                taskNotesOnDesktop = false
            case .notes:
                taskNotesOnDesktop = true
                deskView = .notes
            case .rail:
                taskNotesOnDesktop = true
                deskView = .rail
            case .both:
                taskNotesOnDesktop = true
                deskView = .both
            }
        }
    }
}

// MARK: - Which tasks go where

/// Which tasks go where on the desktop. No windows here, so it can be tested.
enum DeskPick {
    /// A task you added yourself (not from school).
    static func isMine(_ g: DeadlineGroup) -> Bool { g.entries.allSatisfy { $0.source == .manual } }

    /// Sticky notes: your own tasks, plus the next few from school (all of them if you like). With the rail too,
    /// only your own tasks (school tasks are on the rail).
    static func notes(_ all: [DeadlineGroup], config: Config) -> [DeadlineGroup] {
        guard config.taskNotesOnDesktop, config.deskView != .rail else { return [] }
        let mine = all.filter { isMine($0) }
        if config.deskView == .both { return mine }
        let school = all.filter { !isMine($0) }
        let limit = config.deskNoteCount <= 0 ? school.count : min(config.deskNoteCount, school.count)
        return Array(school.prefix(limit)) + mine
    }

    /// The rail: every task, or school tasks only when your own are sticky notes beside it.
    static func rail(_ all: [DeadlineGroup], config: Config) -> [DeadlineGroup] {
        guard config.taskNotesOnDesktop, config.deskView != .notes else { return [] }
        return config.deskView == .both ? all.filter { !isMine($0) } : all
    }
}

// MARK: - Where things sit (this Mac only)

/// Where each note, the rail and the spike sit on your desktop. Kept in this Mac's preferences, because it depends
/// on this Mac's screen.
@MainActor
final class DeskPlaces {
    static let shared = DeskPlaces()
    private let key = "deskPlaces"
    /// Goes up when a desktop window changes size, so places saved before are moved to match (once).
    static let version = 2
    private let versionKey = "deskPlacesVersion"
    private var spots: [String: DeskSpot] = [:]
    private var loaded = false

    func spot(_ id: String) -> DeskSpot? {
        load()
        return spots[id]
    }

    func set(_ id: String, _ spot: DeskSpot) {
        load()
        spots[id] = spot
        save()
    }

    private func save() {
        // The demo starts from the same places every time, so it keeps them in memory only.
        guard !Demo.isOn, let data = try? JSONEncoder().encode(spots) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    /// The rail's place, and how long you've pulled it.
    func setRail(_ frame: NSRect) {
        load()
        spots["rail"] = DeskSpot(x: Double(frame.minX), y: Double(frame.minY))
        spots["rail:size"] = DeskSpot(x: Double(frame.width), y: Double(frame.height))
        save()
    }

    /// A place is its window's bottom-left corner. Windows that grew (version 2: more room around a note for it to
    /// swing in, and a taller printer) are moved by as much, so everything stays exactly where you left it.
    static func upgraded(_ old: [String: DeskSpot]) -> [String: DeskSpot] {
        old.reduce(into: [:]) { out, item in
            var spot = item.value
            if item.key.hasPrefix("note:") {
                spot.x -= 16
                spot.y -= 16
            } else if item.key == "printer" {
                spot.y -= 50
            }
            out[item.key] = spot
        }
    }

    /// Forgets the places of notes for tasks that are gone (done long ago, deleted), once there are many.
    func prune(keeping live: Set<String>) {
        load()
        guard spots.count > 150 else { return }
        spots = spots.filter { !$0.key.hasPrefix("note:") || live.contains($0.key) }
        save()
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard !Demo.isOn else { return }
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: key), let saved = try? JSONDecoder().decode([String: DeskSpot].self, from: data) {
            spots = saved
        }
        if defaults.integer(forKey: versionKey) < Self.version {
            defaults.set(Self.version, forKey: versionKey)
            guard !spots.isEmpty else { return }
            spots = Self.upgraded(spots)
            save()
        }
    }
}

// MARK: - Making room for widgets

/// Your Mac's own desktop widgets. They sit just above Listy's paper, so paper with no place of its own yet starts
/// beside them instead of underneath.
@MainActor
enum DeskWidgets {
    /// Where they are, in screen points with y going up.
    static func frames() -> [CGRect] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return [] }
        let icons = Int(CGWindowLevelForKey(.desktopIconWindow))
        let screen = NSScreen.screens.first?.frame ?? .zero
        let me = Int(ProcessInfo.processInfo.processIdentifier)
        return list.compactMap { w in
            guard let layer = w[kCGWindowLayer as String] as? Int, layer > icons, layer < icons + 20,
                  (w[kCGWindowOwnerPID as String] as? Int) != me,
                  let b = w[kCGWindowBounds as String] as? [String: Double],
                  let x = b["X"], let y = b["Y"], let width = b["Width"], let height = b["Height"],
                  // (Not the strip behind the menu bar, which is as wide as the screen.)
                  width > 60, height > 60, width < Double(screen.width) * 0.9 else { return nil }
            return CGRect(x: x, y: Double(screen.maxY) - y - height, width: width, height: height)
        }
    }

    /// The usual place, or the nearest one along (then further down) that keeps `seen`, the part of the window with
    /// something in it, clear of every widget.
    static func clear(_ usual: NSPoint, seen: CGRect, screen: NSRect, widgets: [CGRect]) -> NSPoint {
        guard !widgets.isEmpty else { return usual }
        func free(_ o: NSPoint) -> Bool { !covered(seen.offsetBy(dx: o.x, dy: o.y), by: widgets) }
        var down: CGFloat = 0
        while usual.y - down + seen.minY > screen.minY {
            var along: CGFloat = 0
            while usual.x + along + seen.maxX < screen.maxX {
                let o = NSPoint(x: usual.x + along, y: usual.y - down)
                if free(o) { return o }
                along += 40
            }
            down += 60
        }
        return usual
    }

    /// Whether a widget would sit on top of something here.
    static func covered(_ r: CGRect, by widgets: [CGRect]) -> Bool {
        widgets.contains { $0.insetBy(dx: -8, dy: -8).intersects(r) }
    }
}

// MARK: - The windows

/// Opens and closes the desktop windows as your tasks and settings change.
@MainActor
final class DeskWindows {
    /// A sticky note, the area it's drawn in, and the room around it for its tape, its shadow and its swing.
    static let notePaper = CGSize(width: 206, height: 206)
    static let noteArea = CGSize(width: 220, height: 228)
    static let margin: CGFloat = 46
    /// From the note's edge to its window's edge.
    static let noteRoom = CGSize(width: margin + (noteArea.width - notePaper.width) / 2, height: margin + (noteArea.height - notePaper.height) / 2)
    static let spikeMargin: CGFloat = 12
    static let railHeight: CGFloat = 410
    /// A note made from the menu bar or another note: it opens ready to type in.
    static var editOnOpen: Set<String> = []
    /// The first note, for demo screenshots of Done.
    static var firstNoteKey: String?
    /// The spike's window, where receipts from the printer can be dropped.
    static weak var spikeWindow: NSWindow?

    private var notes: [String: NotePanel] = [:]
    private var rail: NotePanel?
    private var spike: NotePanel?
    /// The notes that were there when Listy opened are up; any after that are new, so their tape is put on as you watch.
    private var settled = false
    private var watch: AnyCancellable?
    private var screens: AnyCancellable?
    private let engine: SyncEngine
    private let completions: CompletionStore
    private let store: ConfigStore
    private let kitchen: Kitchen
    private let wrap: (AnyView) -> AnyView

    init(engine: SyncEngine, completions: CompletionStore, store: ConfigStore, kitchen: Kitchen, wrap: @escaping (AnyView) -> AnyView) {
        self.engine = engine
        self.completions = completions
        self.store = store
        self.kitchen = kitchen
        self.wrap = wrap
    }

    func start() {
        let changes: [AnyPublisher<Void, Never>] = [
            kitchen.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            completions.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            store.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            engine.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
        ]
        watch = Publishers.MergeMany(changes)
            .debounce(for: .milliseconds(80), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.sync() }
        screens = NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.rescue() }
        sync()
    }

    /// Puts everything away (someone signed out).
    func stop() {
        watch = nil
        screens = nil
        for (_, p) in notes { p.orderOut(nil) }
        notes = [:]
        rail?.orderOut(nil)
        rail = nil
        spike?.orderOut(nil)
        spike = nil
        Self.spikeWindow = nil
        settled = false
    }

    /// After a screen is unplugged or changes size, anything no longer on a screen comes back where it can be seen.
    func rescue() {
        for (key, p) in notes where Self.onScreen(DeskSpot(x: Double(p.frame.minX), y: Double(p.frame.minY)), size: p.frame.size) == nil {
            p.setFrameOrigin(freeOrigin(ignoring: key))
            DeskPlaces.shared.set("note:" + key, DeskSpot(x: Double(p.frame.minX), y: Double(p.frame.minY)))
        }
        if let r = rail {
            let lost = Self.onScreen(DeskSpot(x: Double(r.frame.minX), y: Double(r.frame.minY)), size: r.frame.size) == nil
            let to = lost ? Self.railFrame() : RailStretch.within(r.frame, screen: r.screen?.visibleFrame ?? Self.screen)
            if to != r.frame {
                r.setFrame(to, display: true)
                DeskPlaces.shared.setRail(to)
            }
        }
        if let sp = spike, Self.onScreen(DeskSpot(x: Double(sp.frame.minX), y: Double(sp.frame.minY)), size: sp.frame.size) == nil {
            sp.setFrameOrigin(Self.spikeOrigin())
            DeskPlaces.shared.set("spike", DeskSpot(x: Double(sp.frame.minX), y: Double(sp.frame.minY)))
        }
    }

    static func noteGroups(kitchen: Kitchen, config: Config) -> [DeadlineGroup] {
        DeskPick.notes(kitchen.open + kitchen.anytime, config: config)
    }

    static func railGroups(kitchen: Kitchen, config: Config) -> [DeadlineGroup] {
        DeskPick.rail(kitchen.open + kitchen.anytime, config: config)
    }

    func sync() {
        let cfg = store.config
        let on = cfg.taskNotesOnDesktop
        let wanted = Self.noteGroups(kitchen: kitchen, config: cfg)
        Self.firstNoteKey = wanted.first?.taskKey
        let keys = Set(wanted.map(\.taskKey))
        DeskPlaces.shared.prune(keeping: Set((kitchen.open + kitchen.anytime).map { "note:" + $0.taskKey }))
        for (key, panel) in notes where !keys.contains(key) {
            panel.orderOut(nil)
            notes[key] = nil
        }
        for g in wanted where notes[g.taskKey] == nil {
            openNote(g, fresh: settled)
        }
        settled = settled || !wanted.isEmpty || !on

        let wantRail = on && cfg.deskView != .notes
        if wantRail {
            if rail == nil { openRail() }
        } else if let r = rail {
            r.orderOut(nil)
            rail = nil
        }

        // The spike is where done sticky notes go (and rail tickets, if you spike them).
        let stickyDones = on && cfg.deskView != .rail
        let railSpikes = on && cfg.deskView != .notes && cfg.deskDoneSpike
        // The receipt printer's receipts get spiked too.
        if stickyDones || railSpikes || cfg.deskPrinter {
            if spike == nil { openSpike() }
        } else if let s = spike {
            s.orderOut(nil)
            spike = nil
        }
        Self.spikeWindow = spike
    }

    // MARK: Places

    /// The screen with the menu bar (NSScreen.main is whichever screen has the active window, which moves around).
    static var screen: NSRect { (NSScreen.screens.first ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900) }

    static var noteWindow: NSSize { NSSize(width: noteArea.width + margin * 2, height: noteArea.height + margin * 2) }

    /// Where note `index` goes the first time: in rows from the top right, a little off the grid like notes put up
    /// by hand. When the right side is full, the next ones pile on a little lower and to the left.
    static func noteOrigin(index: Int) -> NSPoint {
        let s = screen
        let w = noteArea.width + 34
        let h = noteArea.height + 26
        let perRow = max(1, min(4, Int((s.width * 0.6) / w)))
        let rows = max(1, Int((s.height - 40) / h))
        let capacity = perRow * rows
        let pile = CGFloat(index / capacity)
        let slot = index % capacity
        let col = CGFloat(slot % perRow)
        let row = CGFloat(slot / perRow)
        let jx = CGFloat((index * 37) % 31) - 15
        let jy = CGFloat((index * 53) % 23) - 11
        return NSPoint(x: s.maxX + 18 - margin - (col + 1) * w + jx - pile * 24, y: s.maxY + 10 - margin - (row + 1) * h + jy - pile * 20)
    }

    /// Where the rail goes the first time: along the bottom, as many whole tickets as sit comfortably (three to five).
    static func railFrame() -> NSRect {
        let s = screen
        let room = max(RailStretch.length(tickets: 3), min(s.width - 260, RailStretch.length(tickets: 5)))
        let width = min(s.width, RailStretch.length(tickets: RailStretch.fits(room)))
        return NSRect(x: s.minX + max(0, (s.width - width) / 2 - 80), y: s.minY + 8, width: width, height: railHeight)
    }

    /// The rail as you left it (its place, and how long you'd pulled it), or its usual place.
    static func savedRail() -> NSRect {
        let usual = railFrame()
        var size = usual.size
        if let kept = DeskPlaces.shared.spot("rail:size") { size.width = max(RailStretch.least, CGFloat(kept.x)) }
        guard let origin = onScreen(DeskPlaces.shared.spot("rail"), size: size) else { return usual }
        let frame = NSRect(origin: origin, size: size)
        let on = NSScreen.screens.map(\.visibleFrame).first { $0.intersects(frame) } ?? screen
        return RailStretch.within(frame, screen: on)
    }

    static func spikeOrigin() -> NSPoint {
        let s = screen
        return NSPoint(x: s.maxX - SpikeView.size.width - spikeMargin * 2 - 16, y: s.minY + 4)
    }

    /// A saved place, if it's still on one of your screens.
    static func onScreen(_ spot: DeskSpot?, size: NSSize) -> NSPoint? {
        guard let spot else { return nil }
        let frame = NSRect(x: spot.x, y: spot.y, width: size.width, height: size.height)
        let visible = NSScreen.screens.contains { $0.visibleFrame.intersects(frame.insetBy(dx: size.width * 0.3, dy: size.height * 0.3)) }
        return visible ? NSPoint(x: spot.x, y: spot.y) : nil
    }

    // MARK: Opening

    private func panel(_ frame: NSRect, title: String) -> NotePanel {
        let p = NotePanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        p.level = NoteWindows.desktopLevel
        p.title = title
        return p
    }

    /// The first spot (top right first) where a new note doesn't cover one that's already up or sit under a widget.
    private func freeOrigin(ignoring skip: String? = nil) -> NSPoint {
        let size = Self.noteWindow
        let inside = Self.margin + 40
        let taken = notes.filter { $0.key != skip }.values.map { $0.frame.insetBy(dx: inside, dy: inside) }
        let widgets = DeskWidgets.frames()
        for i in 0..<80 {
            let o = Self.noteOrigin(index: i)
            let window = NSRect(origin: o, size: size)
            if taken.contains(where: { $0.intersects(window.insetBy(dx: inside, dy: inside)) }) { continue }
            if DeskWidgets.covered(window.insetBy(dx: Self.noteRoom.width, dy: Self.noteRoom.height), by: widgets) { continue }
            return o
        }
        return Self.noteOrigin(index: notes.count)
    }

    private func openNote(_ g: DeadlineGroup, fresh: Bool = false) {
        let size = Self.noteWindow
        let mine = engine.manualTask(for: g)
        let saved = DeskPlaces.shared.spot("note:" + g.taskKey) ?? mine?.desk
        let origin = Self.onScreen(saved, size: size) ?? freeOrigin()
        let p = panel(NSRect(origin: origin, size: size), title: "Listy note: \(g.title)")
        let ref = WindowRef()
        ref.window = p
        p.contentView = DeskHosting(rootView: wrap(AnyView(DeskNoteView(key: g.taskKey, window: ref, fresh: fresh))))
        p.orderFrontRegardless()
        notes[g.taskKey] = p
    }

    private func openRail() {
        let p = panel(Self.savedRail(), title: "Listy rail")
        let ref = WindowRef()
        ref.window = p
        p.contentView = DeskHosting(rootView: wrap(AnyView(DeskRailView(window: ref))))
        p.orderFrontRegardless()
        rail = p
    }

    private func openSpike() {
        let size = NSSize(width: SpikeView.size.width + Self.spikeMargin * 2, height: SpikeView.size.height + Self.spikeMargin * 2)
        let origin = Self.onScreen(DeskPlaces.shared.spot("spike"), size: size) ?? Self.spikeOrigin()
        let p = panel(NSRect(origin: origin, size: size), title: "Listy spike")
        let ref = WindowRef()
        ref.window = p
        p.contentView = DeskHosting(rootView: wrap(AnyView(DeskSpikeView(window: ref))))
        p.orderFrontRegardless()
        spike = p
    }
}

/// Desktop windows sit behind everything and are never the active window, so the first click has to count:
/// Done, a checkbox or a drag works on the first click instead of only waking the window up.
final class DeskHosting<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

// MARK: - Moving a desktop window

/// Moves a window with the mouse. The window follows the pointer exactly (no drift), and the place is saved
/// when you let go.
struct WindowDrag {
    let window: WindowRef
    let place: String

    @MainActor
    func changed(_ start: inout (mouse: NSPoint, origin: NSPoint)?) {
        guard let w = window.window else { return }
        let mouse = NSEvent.mouseLocation
        if start == nil {
            start = (mouse, w.frame.origin)
            Demo.log("drag " + place)
        }
        if let s = start {
            w.setFrameOrigin(NSPoint(x: s.origin.x + mouse.x - s.mouse.x, y: s.origin.y + mouse.y - s.mouse.y))
        }
    }

    @MainActor
    func ended() {
        guard let w = window.window else { return }
        Demo.log("dropped " + place)
        DeskPlaces.shared.set(place, DeskSpot(x: Double(w.frame.origin.x), y: Double(w.frame.origin.y)))
    }
}

// MARK: - A task as a note on the desktop

struct DeskNoteView: View {
    let key: String
    let window: WindowRef
    /// Just put up (not one that was there when Listy opened): its tape goes on as you watch.
    let fresh: Bool
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var completions: CompletionStore
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var kitchen: Kitchen

    @State private var editing = false
    @State private var text = ""
    @State private var hovering = false
    @State private var lifted = false
    @State private var pressed = false
    @State private var crumple = false
    @State private var finishing = false
    /// Carries the note: its window follows your hand and the paper swings from where you hold it.
    @State private var carrier: PaperCarrier
    /// How far its tape is peeled: 0 stuck down, 1 off.
    @State private var peel: CGFloat
    @State private var pickingDue = false
    @State private var dueDraft = Date()

    init(key: String, window: WindowRef, fresh: Bool = false) {
        self.key = key
        self.window = window
        self.fresh = fresh
        let c = PaperCarrier(paper: DeskWindows.notePaper, room: DeskWindows.noteRoom, lean: 9, curl: 0)
        c.tilt = Self.tilt(key)
        // Room for the lifted shadow, and for how much bigger it looks in your hand.
        c.keep = 20
        _carrier = State(initialValue: c)
        _peel = State(initialValue: fresh ? 1 : 0)
    }

    var group: DeadlineGroup? { (kitchen.open + kitchen.anytime).first { $0.taskKey == key } }

    static func tilt(_ key: String) -> Double {
        let tilts: [Double] = [-3.2, 2.1, -1.4, 2.8, -0.7, 1.5, -2.3, 3.4, -2.8]
        return tilts[PaperTone.seed(key) % tilts.count]
    }

    var body: some View {
        if let g = group {
            note(g)
        }
    }

    /// On the desktop a task is always a sticky note (order tickets hang on the rail instead).
    func note(_ g: DeadlineGroup) -> some View {
        let tilt: Double = Self.tilt(key)
        let scale: CGFloat = lifted ? 1.05 : (pressed ? 0.975 : 1)
        let angle: Double = crumple ? tilt + 70 : (lifted || editing ? tilt * 0.3 : tilt)
        let mask: GestureMask = editing ? .subviews : .all
        // One click to write on it; press and drag to move it.
        let click = TapGesture().onEnded { begin(g) }
        return face(g)
            .frame(width: DeskWindows.notePaper.width, height: DeskWindows.notePaper.height)
            .overlay(alignment: .top) {
                // (Its end lifts a little under your pointer.)
                FlutteringTape(carrier: carrier, seed: PaperTone.seed(key), amount: hovering && !editing ? max(peel, 0.17) : peel)
            }
            .modifier(HeldTurn(carrier: carrier, scale: scale))
            .scaleEffect(crumple ? 0.1 : 1)
            .rotationEffect(.degrees(angle))
            .blur(radius: crumple ? 2 : 0)
            .opacity(crumple ? 0 : 1)
            .contentShape(Rectangle())
            .gesture(moveGesture().exclusively(before: click), including: mask)
            .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
            .contextMenu { menu(g) }
            .popover(isPresented: $pickingDue, arrowEdge: .bottom) { duePicker }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onReceive(NotificationCenter.default.publisher(for: .listyDemoFinish)) { _ in
                if engine.demo, DeskWindows.firstNoteKey == key { finish(g) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .listyDemoWrite)) { _ in
                if engine.demo, DeskWindows.firstNoteKey == key { begin(g) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .listyDemoCarry)) { _ in
                if engine.demo, DeskWindows.firstNoteKey == key { demoCarry() }
            }
            // Click anywhere else and what you wrote is kept, like putting the pen down.
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification, object: window.window)) { _ in
                if editing { save(g) }
            }
            .onAppear {
                if fresh, peel > 0 { withAnimation(.easeOut(duration: 0.34).delay(0.12)) { peel = 0 } }
                if DeskWindows.editOnOpen.remove(key) != nil {
                    text = ""
                    editing = true
                    window.window?.makeKey()
                }
            }
    }

    func face(_ g: DeadlineGroup) -> some View {
        let now = Date()
        let mine = engine.manualTask(for: g)
        let station = Rail.station(g, Stations.list(store.config))
        let undated = g.undated
        let due = g.due(cal: store.calendar)
        let countdown: String = undated ? "Anytime" : Countdown.text(to: due, now: now)
        let note: String? = mine != nil ? mine?.note : completions.note(g)
        let hint: String = mine != nil ? "First line is the title" : "Your note on this task"
        return StickyFace(paper: mine?.board?.paper ?? PostIt.paper(for: station.color), header: g.course ?? (mine == nil ? station.name : nil),
                          title: g.title, note: note, due: countdown, dueUrgent: !undated && due.timeIntervalSince(now) < 86_400,
                          cooking: completions.fired[g.taskKey] != nil, lifted: lifted,
                          editing: editing, text: $text, editHint: hint,
                          onSave: { save(g) }, titleWhileWriting: mine == nil, onDone: { finish(g) })
    }

    // MARK: Moving

    /// Press and drag: the tape peels back and the note comes away in your hand; let go and it's taped up right there.
    func moveGesture() -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { _ in
                if !carrier.held { pickUp() }
                carrier.follow()
            }
            .onEnded { _ in putDown() }
    }

    func pickUp() {
        guard let w = window.window, !finishing else { return }
        Demo.log("drag note:" + key)
        Sounds.play(.peel)
        // In front of the other paper while you carry it.
        w.orderFrontRegardless()
        carrier.grab(window: w)
        withAnimation(.spring(response: 0.24, dampingFraction: 0.72)) { lifted = true }
        withAnimation(.easeOut(duration: 0.24)) { peel = TapeSpot.held }
    }

    func putDown() {
        guard carrier.held else { return }
        carrier.letGo()
        Demo.log("dropped note:" + key)
        if Demo.isOn { Demo.log(carrier.everCut ? "note cut off while carried" : "note carried whole") }
        if let w = window.window {
            DeskPlaces.shared.set("note:" + key, DeskSpot(x: Double(w.frame.origin.x), y: Double(w.frame.origin.y)))
        }
        withAnimation(.spring(response: 0.26, dampingFraction: 0.7)) { lifted = false }
        // The tape rolls flat again, and your thumb presses it on.
        withAnimation(.easeInOut(duration: 0.2)) { peel = 0 }
        runAfter(0.15) {
            guard !carrier.held else { return }
            Sounds.play(.stick)
            withAnimation(.easeOut(duration: 0.08)) { pressed = true }
            runAfter(0.09) { withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { pressed = false } }
        }
    }

    /// Demo screenshots and checks: a pretend hand picks it up near a corner, carries it around and puts it down.
    func demoCarry() {
        guard let w = window.window else { return }
        let hand = DemoHand(start: NSPoint(x: w.frame.midX - 60, y: w.frame.midY + 70), mirrored: true)
        carrier.pointer = { hand.now }
        pickUp()
        runAfter(DemoHand.seconds) { putDown() }
    }

    // MARK: Writing on it

    func begin(_ g: DeadlineGroup) {
        guard !editing else { return }
        if let t = engine.manualTask(for: g) {
            text = BoardText.join(title: t.title, note: t.note)
        } else {
            text = completions.note(g) ?? ""
        }
        editing = true
        window.window?.makeKey()
        if engine.demo { Demo.log("desk note writing") }
    }

    func save(_ g: DeadlineGroup) {
        guard editing else { return }
        editing = false
        guard var t = engine.manualTask(for: g) else {
            // A task from school: what you write is your note on it (the title stays as your school wrote it).
            let n = text.trimmingCharacters(in: .whitespacesAndNewlines)
            completions.setNote(g, n.isEmpty ? nil : n)
            return
        }
        let words = BoardText.words(text)
        if words.title.isEmpty {
            // A brand-new note left empty goes away; an emptied note keeps its old words.
            if t.title == "New note" && (t.note ?? "").isEmpty { engine.deleteManual(id: t.id) }
            return
        }
        guard t.title != words.title || (t.note ?? "") != (words.note ?? "") else { return }
        t.title = words.title
        t.note = words.note
        engine.saveManual(t)
    }

    // MARK: Done

    /// Done: the note crumples and goes on the spike.
    func finish(_ g: DeadlineGroup) {
        guard !finishing else { return }
        finishing = true
        if editing { save(g) }
        let cal = store.calendar
        // The tape comes off, then the note crumples.
        Sounds.play(.peel)
        withAnimation(.easeIn(duration: 0.18)) { peel = 1 }
        runAfter(0.13) {
            Sounds.play(.crumple)
            withAnimation(.easeIn(duration: 0.38)) { crumple = true }
        }
        runAfter(0.55) {
            if !completions.isDone(g) { completions.toggle(g, cal: cal, spike: true) }
            if engine.demo { Demo.log("desk note done") }
            DeskUndo.shared.offer(g.title) { [completions] in completions.undo(g.taskKey) }
        }
    }

    // MARK: Menu

    @ViewBuilder func menu(_ g: DeadlineGroup) -> some View {
        let mine = engine.manualTask(for: g)
        let cal = store.calendar
        let now = Date()
        let fmt = Fmt(tz: store.timeZone)
        Button { finish(g) } label: { Label("Done", systemImage: "checkmark") }
        Button { begin(g) } label: { Label(mine != nil ? "Edit" : "Write on it", systemImage: "pencil") }
        Button { completions.toggleFire(g) } label: {
            Label(completions.fired[g.taskKey] == nil ? "Start cooking" : "Stop cooking", systemImage: "flame")
        }
        Menu {
            ForEach(Rail.holdOptions(for: g, cal: cal, now: now), id: \.self) { o in
                Button(o.label + " · " + fmt.string(o.date, "EEE MMM d")) { completions.hold(g, until: o.date) }
            }
        } label: { Label("Hold until", systemImage: "pause") }
        if let t = mine {
            Button {
                dueDraft = t.isUndated ? Date().addingTimeInterval(3600) : t.due
                pickingDue = true
            } label: { Label("Due…", systemImage: "calendar") }
            Menu {
                ForEach(BoardLayout.papers, id: \.self) { c in
                    Button(BoardLayout.paperName(c)) {
                        var s = t.board ?? BoardLayout.free(among: engine.manualTasks.compactMap(\.board), seed: engine.manualTasks.count)
                        s.paper = c
                        engine.setBoardSpot(t.id, s)
                    }
                }
            } label: { Label("Color", systemImage: "paintpalette") }
        }
        Button { AppModel.shared.showTask(g.taskKey) } label: { Label("Details", systemImage: "info.circle") }
        Divider()
        Button { DeskActions.newNote(engine: engine, store: store, near: window.window) } label: { Label("New note", systemImage: "plus") }
        DeskSettingsMenu()
        Divider()
        if let t = mine {
            // (By the task's own id: a repeating task's notes carry the date in theirs.)
            Button(role: .destructive) { engine.deleteManual(id: t.id) } label: { Label("Delete", systemImage: "trash") }
        } else {
            Button { completions.void(g) } label: { Label("Not for me", systemImage: "eye.slash") }
        }
    }

    var duePicker: some View {
        HStack(spacing: Space.s) {
            DatePicker("Due", selection: $dueDraft, displayedComponents: [.date, .hourAndMinute])
                .datePickerStyle(.field)
                .labelsHidden()
            IconButton(symbol: "checkmark", name: "Save", prominent: true, size: 28) {
                if let g = group, var t = engine.manualTask(for: g) {
                    t.noDueDate = false
                    t.allDay = false
                    t.due = dueDraft
                    engine.saveManual(t)
                }
                pickingDue = false
            }
            .keyboardShortcut(.defaultAction)
        }
        .padding(Space.m)
    }
}

// MARK: - The rail on the desktop

struct DeskRailView: View {
    let window: WindowRef
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var completions: CompletionStore
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var kitchen: Kitchen

    @State private var burning: [String: CGFloat] = [:]
    /// The ticket the knobs last slid to.
    @State private var target: String?
    /// Moves the rail and swings the hanging tickets, like paper on a moving line. (Only the swing redraws while
    /// you move it; the tickets themselves don't.)
    @State private var carrier = PaperCarrier(paper: CGSize(width: TicketView.width, height: 300), room: CGSize(width: 200, height: 200), lean: 4.6, curl: 0)
    /// Pulls its ends.
    @StateObject private var puller = RailPuller()
    /// How many whole tickets show at the length you've pulled it to.
    @State private var fits = 4

    var body: some View {
        let tickets = DeskWindows.railGroups(kitchen: kitchen, config: store.config)
        VStack(spacing: 0) {
            bar
            if tickets.isEmpty { clean } else { line(tickets) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // In front of the tickets, so the whole of an end can be caught.
        .overlay(alignment: .top) { railEnds(tickets) }
        // (A whole number, so pulling the rail only redraws it when one more ticket fits.)
        .onGeometryChange(for: Int.self) { proxy in RailStretch.fits(proxy.size.width) } action: { n in fits = n }
        .onReceive(NotificationCenter.default.publisher(for: .listyDemoStretch)) { _ in
            if engine.demo, let w = window.window { puller.demo(window: w, carrier: carrier) }
        }
        .animation(.easeInOut(duration: 0.3), value: tickets.map(\.id))
        // A ticket that arrives (or comes back with Undo) prints, with the printer's sound.
        .onChange(of: tickets.map(\.id)) { old, new in
            if !Set(new).subtracting(old).isEmpty { Sounds.play(.printLine) }
        }
        // Click anywhere else and what you wrote on a ticket is kept.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification, object: window.window)) { _ in
            NotificationCenter.default.post(name: .listyStopWriting, object: nil)
        }
    }

    /// The steel bar, with a grip plate in the middle: hold it (or anywhere on the bar) and drag to move the rail.
    var bar: some View {
        SteelRail(inset: 12, brackets: false)
            .padding(.vertical, 11)
            .overlay(RailGrip())
            .background(Color.black.opacity(0.01))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .onChanged { _ in
                        if !carrier.held, let w = window.window {
                            // Tickets hang from their clips, at the top.
                            carrier.grab(window: w, grip: CGPoint(x: TicketView.width / 2, y: 0))
                            Demo.log("drag rail")
                        }
                        carrier.follow()
                    }
                    .onEnded { _ in
                        // Let go: the tickets swing back and settle.
                        carrier.letGo()
                        WindowDrag(window: window, place: "rail").ended()
                        Sounds.play(.stick)
                    }
            )
            .help("Drag the rail to move it")
            .contextMenu {
                Button { DeskActions.newNote(engine: engine, store: store, near: nil) } label: { Label("New task…", systemImage: "plus") }
                Button { AppModel.shared.show(.orders) } label: { Label("Open Listy", systemImage: "macwindow") }
                Divider()
                DeskSettingsMenu()
            }
    }

    /// Nothing to hang.
    var clean: some View {
        VStack(spacing: 4) {
            Text("KITCHEN'S CLEAN")
                .font(.receipt(12, weight: .bold))
            Text("Nothing cooking.")
                .font(.hand(15))
                .foregroundStyle(Ink.blue)
        }
        .foregroundStyle(Ink.print)
        .padding(.horizontal, 22)
        .padding(.vertical, 16)
        .background(ReceiptPaper(seed: 7))
        .padding(.top, -4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 40)
    }

    /// The tickets, hanging in a line.
    func line(_ tickets: [DeadlineGroup]) -> some View {
        let now = Date()
        let cal = store.calendar
        let fmt = Fmt(tz: store.timeZone)
        let list = Stations.list(store.config)
        return ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: RailStretch.gap) {
                    ForEach(tickets) { g in
                        let seed = PaperTone.seed(g.taskKey)
                        ticket(g, list: list, now: now, cal: cal, fmt: fmt)
                            .modifier(BurnAway(progress: burning[g.taskKey] ?? 0, embers: true, seed: seed))
                            // Each ticket hangs from its clip and swings a little differently.
                            .modifier(HeldTurn(carrier: carrier, share: 0.75 + Double(seed % 50) / 100, anchor: .top))
                            .fadesAtTheEnd()
                            // A new ticket prints onto the rail.
                            .transition(.feedIn)
                            .id(g.id)
                    }
                }
                // (Room at the ends for the first and last tickets to swing.)
                .padding(.horizontal, RailStretch.ends / 2)
                .padding(.bottom, 34)
            }
            // No scroll bar hanging under the tickets: slide with the knobs, a trackpad or Shift-scroll.
            .scrollIndicators(.never)
            .onChange(of: target) { _, id in
                guard let id else { return }
                // Where the first ticket hangs at the start, clear of the end cap.
                let room = max(1, (window.window?.frame.width ?? RailStretch.length(tickets: 5)) - TicketView.width)
                let spot = UnitPoint(x: RailStretch.ends / 2 / room, y: 0)
                withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { proxy.scrollTo(id, anchor: spot) }
            }
        }
        .padding(.top, -14)
        .onReceive(NotificationCenter.default.publisher(for: .listyDemoFinish)) { _ in
            if engine.demo, store.config.deskView == .rail, let g = tickets.first { serve(g, cal: cal) }
        }
    }

    /// The end caps you pull to make the rail longer or shorter. When there are more tickets than fit, a knob beside
    /// each slides them along, like pushing them down the line by hand.
    func railEnds(_ tickets: [DeadlineGroup]) -> some View {
        let more = tickets.count > fits
        return HStack(spacing: 4) {
            RailCap(end: .left, window: window, puller: puller, carrier: carrier)
            if more { RailKnob(symbol: "chevron.left", help: "Slide the tickets right") { slide(-1, tickets) } }
            Spacer(minLength: 0)
            if more { RailKnob(symbol: "chevron.right", help: "Slide the tickets left") { slide(1, tickets) } }
            RailCap(end: .right, window: window, puller: puller, carrier: carrier)
        }
        .frame(height: 36)
    }

    /// Slides on by as many tickets as show, so you see the next ones.
    func slide(_ direction: Int, _ tickets: [DeadlineGroup]) {
        guard !tickets.isEmpty else { return }
        let last = max(0, tickets.count - fits)
        let now = min(last, tickets.firstIndex { $0.id == target } ?? 0)
        let next = max(0, min(last, now + direction * fits))
        target = tickets[next].id
        Sounds.play(.peel)
    }

    func ticket(_ g: DeadlineGroup, list: [StationDef], now: Date, cal: Calendar, fmt: Fmt) -> some View {
        TicketView(
            group: g, station: Rail.station(g, list), fired: completions.fired[g.taskKey],
            steps: completions.steps(g), cookedMinutes: completions.cookedMinutes(g.taskKey),
            headsUpDays: Stations.isExam(g, in: list) ? store.config.examHeadsUpDays : 0,
            now: now, cal: cal, fmt: fmt,
            onFire: { completions.toggleFire(g) },
            onCook: {
                AppModel.shared.cook?.open(for: g)
                AppModel.shared.show(.orders)
            },
            onServe: { serve(g, cal: cal) },
            onOpen: { AppModel.shared.showTask(g.taskKey) },
            onToggleStep: { completions.toggleStep(g, $0) },
            onHold: { completions.hold(g, until: $0) },
            onVoid: { completions.void(g) },
            note: completions.note(g),
            onNote: { completions.setNote(g, $0) },
            onBoard: engine.manualTask(for: g).map { $0.board != nil },
            onPin: { pin in
                guard let t = engine.manualTask(for: g) else { return }
                let taken = engine.manualTasks.compactMap(\.board)
                engine.setBoardSpot(t.id, pin ? BoardLayout.free(among: taken, seed: engine.manualTasks.count + taken.count) : nil)
            },
            onRewrite: Rail.rewrite(g, engine: engine),
            // Typing on the desktop: the rail takes the keyboard while you write.
            onStartWriting: { window.window?.makeKey() },
            writeOnSignal: engine.demo && g.id == DeskWindows.railGroups(kitchen: kitchen, config: store.config).first?.id
        )
    }

    /// Done on the desktop rail: the ticket burns where it hangs (or goes on the spike, if you chose that).
    func serve(_ g: DeadlineGroup, cal: Calendar) {
        let key = g.taskKey
        guard burning[key] == nil, !completions.isDone(g) else { return }
        if store.config.deskDoneSpike {
            completions.toggle(g, cal: cal, spike: true)
            DeskUndo.shared.offer(g.title) { [completions] in completions.undo(key) }
            return
        }
        Sounds.play(.lighter)
        burning[key] = 0.001
        runAfter(0.3) {
            Sounds.play(.burn)
            withAnimation(.easeIn(duration: 1.7)) { burning[key] = 1 }
        }
        runAfter(2.1) {
            if !completions.isDone(g) { completions.toggle(g, cal: cal, spike: false) }
            burning[key] = nil
            if engine.demo { Demo.log("desk ticket burned") }
            DeskUndo.shared.offer(g.title) { [completions] in completions.undo(key) }
        }
    }
}

/// The grip plate on the desktop rail's bar: three ridges you can hold to move the rail.
struct RailGrip: View {
    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(0..<3, id: \.self) { _ in
                Capsule()
                    .fill(LinearGradient(colors: [Color(hex: 0x6E757C), Color(hex: 0xF4F6F8)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: 2.4, height: 9)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0xD9DEE3), Color(hex: 0x8C949C)], startPoint: .top, endPoint: .bottom))
        )
        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(Color.black.opacity(0.25), lineWidth: 0.6))
        .shadow(color: Color.black.opacity(0.25), radius: 1, y: 1)
        .help("Drag to move the rail")
        .accessibilityLabel("Move the rail")
    }
}

/// A small steel knob at the end of the rail.
struct RailKnob: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 8.5, weight: .heavy))
                .foregroundStyle(Color(hex: 0x3A4047))
                .frame(width: 20, height: 20)
                .background(
                    Circle().fill(RadialGradient(colors: [Color(hex: 0xFBFCFD), Color(hex: 0xB9C0C7), Color(hex: 0x6E757C)],
                                                 center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0.5, endRadius: 13))
                )
                .shadow(color: Color.black.opacity(hovering ? 0.4 : 0.28), radius: hovering ? 2 : 1, y: 1)
                .scaleEffect(hovering ? 1.08 : 1)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
        .help(help)
        .accessibilityLabel(help)
    }
}

// MARK: - The spike on the desktop

struct DeskSpikeView: View {
    let window: WindowRef
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var completions: CompletionStore
    @EnvironmentObject var store: ConfigStore
    @State private var dragStart: (mouse: NSPoint, origin: NSPoint)?

    var body: some View {
        let list = Stations.list(store.config)
        ZStack(alignment: .topLeading) {
            SpikeView(slips: completions.spike, stripe: { Rail.slipStripe($0, engine: engine, list: list) }, onBurned: { completions.burnSpike() })
            // A handle over the base for moving the spike (nearly invisible, so it still catches the mouse).
            // (Narrow enough to leave the Burn button beside the base free.)
            Color.black.opacity(0.012)
                .frame(width: 84, height: 34)
                .contentShape(Rectangle())
                .position(x: 88, y: SpikeView.size.height - 20)
                .gesture(
                    DragGesture(minimumDistance: 2, coordinateSpace: .global)
                        .onChanged { _ in WindowDrag(window: window, place: "spike").changed(&dragStart) }
                        .onEnded { _ in
                            dragStart = nil
                            WindowDrag(window: window, place: "spike").ended()
                            Sounds.play(.stick)
                        }
                )
                .help("Drag the base to move the spike")
                .contextMenu {
                    Button { NotificationCenter.default.post(name: .listyBurnSpike, object: nil) } label: { Label("Burn now", systemImage: "flame") }
                    Divider()
                    DeskSettingsMenu()
                }
        }
        .frame(width: SpikeView.size.width, height: SpikeView.size.height)
        .padding(DeskWindows.spikeMargin)
    }
}

// MARK: - Undo, right after Done

/// After Done on the desktop: a small slip by the pointer for a few seconds, with Undo, in case it was a slip of the hand.
@MainActor
final class DeskUndo {
    static let shared = DeskUndo()
    private var panel: NotePanel?
    private var shown = UUID()
    private var action: (@MainActor () -> Void)?

    func offer(_ text: String, symbol: String = "checkmark", label: String = "Done", undo: @escaping @MainActor () -> Void) {
        close()
        action = undo
        let size = NSSize(width: 236, height: 70)
        let mouse = NSEvent.mouseLocation
        var origin = NSPoint(x: mouse.x - size.width / 2, y: mouse.y - size.height - 18)
        if let s = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.screens.first)?.visibleFrame {
            origin.x = min(max(origin.x, s.minX + 6), s.maxX - size.width - 6)
            origin.y = min(max(origin.y, s.minY + 6), s.maxY - size.height - 6)
        }
        let p = NotePanel(contentRect: NSRect(origin: origin, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        p.level = NoteWindows.desktopLevel
        p.title = "Listy: Undo"
        p.contentView = DeskHosting(rootView: UndoSlip(text: text, symbol: symbol, label: label, undo: { [weak self] in
            undo()
            self?.close()
        }))
        p.orderFrontRegardless()
        panel = p
        let id = UUID()
        shown = id
        runAfter(6) { [weak self] in
            if self?.shown == id { self?.close() }
        }
    }

    /// The same as pressing UNDO on the slip that's up (used by the demo's checks).
    func undoNow() {
        let undo = action
        close()
        undo?()
    }

    func close() {
        shown = UUID()
        action = nil
        panel?.orderOut(nil)
        panel = nil
    }
}

/// What just happened to a task, torn off a receipt roll, with an arrow to take it back.
struct UndoSlip: View {
    let text: String
    var symbol = "checkmark"
    /// What the symbol means, for VoiceOver.
    var label = "Done"
    let undo: @MainActor () -> Void

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(Ink.red)
                .accessibilityLabel(label)
            Text(text)
                .font(.receipt(11, weight: .semibold))
                .foregroundStyle(Ink.print)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: undo) { Image(systemName: "arrow.uturn.backward").font(.system(size: 12, weight: .bold)) }
                .buttonStyle(PrintedButtonStyle(tint: Ink.print))
                .help("Undo")
                .accessibilityLabel("Undo")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(ReceiptPaper(seed: 3))
        .padding(8)
        .transition(.opacity)
    }
}

// MARK: - Shared menus and actions

/// What's on your desktop: how your tasks look there, the receipt printer, and the notes you designed.
struct DeskMenuItems: View {
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        Picker("Tasks", selection: $store.config.deskChoice) {
            ForEach(DeskChoice.allCases) { c in Text(c.title).tag(c) }
        }
        .pickerStyle(.inline)
        .labelsHidden()
        Divider()
        Toggle("Receipt printer", isOn: $store.config.deskPrinter)
        Toggle("My sticky notes", isOn: $store.config.notesOnDesktop)
    }
}

/// The same, as one line in a right-click menu on the desktop.
struct DeskSettingsMenu: View {
    var body: some View {
        Menu { DeskMenuItems() } label: { Label("On your desktop", systemImage: "menubar.dock.rectangle") }
    }
}

@MainActor
enum DeskActions {
    /// A new task of your own. As a sticky note it opens ready to type in; with the rail only, Listy's New Task
    /// sheet opens and the task hangs on the rail once you add it.
    static func newNote(engine: SyncEngine, store: ConfigStore, near: NSWindow?) {
        if store.config.taskNotesOnDesktop && store.config.deskView == .rail {
            AppModel.shared.show(.orders)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                NotificationCenter.default.post(name: .animoNewTask, object: nil)
            }
            return
        }
        if !store.config.taskNotesOnDesktop { store.config.deskChoice = .notes }
        var spot: DeskSpot?
        if let w = near { spot = DeskSpot(x: Double(w.frame.origin.x - 40), y: Double(w.frame.origin.y - 40)) }
        let n = TaskNotes.newTask(engine: engine, cal: store.calendar, desk: spot)
        if let spot { DeskPlaces.shared.set("note:" + n.id, spot) }
        DeskWindows.editOnOpen.insert(n.id)
        engine.saveManual(n)
    }
}

extension Notification.Name {
    /// Opens a task's details in the main window.
    static let listyOpenTask = Notification.Name("listyOpenTask")
    /// The spike's "Burn now" from a menu.
    static let listyBurnSpike = Notification.Name("listyBurnSpike")
    /// Keep what's being written on a ticket (you clicked away from the desktop rail).
    static let listyStopWriting = Notification.Name("listyStopWriting")
    /// Demo screenshots: open the first desktop note or rail ticket for writing.
    static let listyDemoWrite = Notification.Name("listyDemoWrite")
    /// Demo screenshots and checks: the first desktop note is picked up and carried around.
    static let listyDemoCarry = Notification.Name("listyDemoCarry")
    /// Demo screenshots and checks: the desktop rail is pulled out to both edges of the screen.
    static let listyDemoStretch = Notification.Name("listyDemoStretch")
}

extension Rail {
    /// The highlighter color for a done slip, from its task's station.
    @MainActor
    static func slipStripe(_ slip: SpikeSlip, engine: SyncEngine, list: [StationDef]) -> Color {
        let st = (engine.groups + engine.anytime).first { $0.taskKey == slip.id }.map { station($0, list) }
            ?? list.first { $0.name.caseInsensitiveCompare(slip.kind) == .orderedSame }
            ?? list.last
        return st?.ink ?? Theme.accent
    }
}

// MARK: - Asked once

/// The first time after this update: how should your desktop look?
struct DeskChooserSheet: View {
    let done: () -> Void
    @EnvironmentObject var store: ConfigStore
    @State private var pointed: DeskChoice?

    var body: some View {
        VStack(spacing: Space.l) {
            Text("Put your tasks on your desktop?").font(.title2.weight(.semibold))
            HStack(spacing: Space.m) {
                ForEach(DeskChoice.allCases) { c in
                    Button {
                        Sounds.play(.serve)
                        store.config.deskChoice = c
                        store.config.deskAsked = true
                        done()
                    } label: { card(c) }
                        .buttonStyle(.plain)
                        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { pointed = h ? c : nil } }
                }
            }
        }
        .padding(Space.xl)
        .frame(width: 860)
    }

    func card(_ c: DeskChoice) -> some View {
        let chosen = pointed == c
        return VStack(alignment: .leading, spacing: Space.s) {
            Group {
                switch c {
                case .off:
                    Image(systemName: "eye.slash").font(.system(size: 26)).foregroundStyle(.tertiary)
                case .notes:
                    ChooserSketch(view: .notes)
                case .rail:
                    ChooserSketch(view: .rail)
                case .both:
                    ChooserSketch(view: .both)
                }
            }
            .frame(height: 96)
            .frame(maxWidth: .infinity)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
            Label(c.title, systemImage: c.symbol).font(.headline)
            Text(c.detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.m)
        .frame(width: 182, alignment: .topLeading)
        .frame(minHeight: 206, alignment: .topLeading)
        .background(Color.primary.opacity(chosen ? 0.06 : 0.02), in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
            .strokeBorder(chosen ? Theme.accent : Theme.hairline, lineWidth: chosen ? 2 : 1))
        .contentShape(Rectangle())
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
