import SwiftUI
import AppKit
import Combine
import QuartzCore

// Your tasks on your Mac's desktop (the "home screen"), behind your other windows:
// - Sticky notes: each task is a sticky note you can drag anywhere. Done sends it onto the spike (or drop it there).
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
    /// From the note's edge to the edge of the frame its place is saved as.
    static let noteInset = CGSize(width: margin + (noteArea.width - notePaper.width) / 2, height: margin + (noteArea.height - notePaper.height) / 2)
    /// More room around that in its window, to bend and swing in. (Saved places leave it out, so notes from before stay
    /// exactly where you put them.)
    static let swingRoom: CGFloat = 46
    /// From the note's edge to its window's edge.
    static let noteRoom = CGSize(width: noteInset.width + swingRoom, height: noteInset.height + swingRoom)

    /// A note's window, from the frame its place is saved as, and back.
    static func noteWindowFrame(_ saved: NSRect) -> NSRect { saved.insetBy(dx: -swingRoom, dy: -swingRoom) }
    static func savedNoteFrame(_ window: NSRect) -> NSRect { window.insetBy(dx: swingRoom, dy: swingRoom) }

    static func spot(ofNoteWindow frame: NSRect) -> DeskSpot {
        let f = savedNoteFrame(frame)
        return DeskSpot(x: Double(f.minX), y: Double(f.minY))
    }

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
        for (key, p) in notes where Self.onScreen(Self.spot(ofNoteWindow: p.frame), size: Self.noteWindow) == nil {
            p.setFrame(Self.noteWindowFrame(NSRect(origin: freeOrigin(ignoring: key), size: Self.noteWindow)), display: true)
            DeskPlaces.shared.set("note:" + key, Self.spot(ofNoteWindow: p.frame))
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
        let taken = NotePanel.taken(except: skip.flatMap { notes[$0] })
        let widgets = DeskWidgets.frames()
        for i in 0..<80 {
            let o = Self.noteOrigin(index: i)
            let paper = NSRect(origin: o, size: Self.noteWindow).insetBy(dx: Self.noteInset.width, dy: Self.noteInset.height)
            if NotePanel.covers(paper, taken) || DeskWidgets.covered(paper, by: widgets) { continue }
            return o
        }
        return Self.noteOrigin(index: notes.count)
    }

    private func openNote(_ g: DeadlineGroup, fresh: Bool = false) {
        let size = Self.noteWindow
        let mine = engine.manualTask(for: g)
        let saved = DeskPlaces.shared.spot("note:" + g.taskKey) ?? mine?.desk
        let origin = Self.onScreen(saved, size: size) ?? freeOrigin()
        let p = panel(Self.noteWindowFrame(NSRect(origin: origin, size: size)), title: "Listy note: \(g.title)")
        p.room = NSEdgeInsets(top: Self.noteRoom.height, left: Self.noteRoom.width, bottom: Self.noteRoom.height, right: Self.noteRoom.width)
        let ref = WindowRef()
        ref.window = p
        p.contentView = DeskHosting(rootView: wrap(AnyView(DeskNoteView(key: g.taskKey, window: ref, fresh: fresh))))
        p.orderFrontRegardless()
        notes[g.taskKey] = p
    }

    private func openRail() {
        let p = panel(Self.savedRail(), title: "Listy rail")
        // (Most tickets are about this long; the rest of its window is room to swing and burn.)
        p.room.bottom = Self.railHeight - 240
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
    /// Finished with: scrunched up, going down onto the spike, or burning (0 whole, 1 gone).
    @State private var crumple = false
    @State private var skewering = false
    @State private var burn: CGFloat = 0
    @State private var finishing = false
    /// Carries the note: its window follows your hand and the paper bends and swings from where you hold it.
    @State private var carrier: PaperCarrier
    /// How far its tape is peeled: 0 stuck down, 1 off.
    @State private var peel: CGFloat
    /// Whether the mouse is down on it. (It goes back to false even if the drag is cut short.)
    @GestureState private var dragging = false
    /// Where it was before you picked it up, for Undo.
    @State private var home: DeskSpot?
    @State private var pickingDue = false
    @State private var dueDraft = Date()

    init(key: String, window: WindowRef, fresh: Bool = false) {
        self.key = key
        self.window = window
        self.fresh = fresh
        let c = PaperCarrier(paper: DeskWindows.notePaper, room: DeskWindows.noteRoom, lean: PaperSwing.noteLean, curl: PaperSwing.noteCurl)
        c.tilt = Self.tilt(key)
        c.spikes = true
        // Room for the lifted shadow, and for how much bigger it looks in your hand.
        c.keep = 20
        _carrier = State(initialValue: c)
        _peel = State(initialValue: fresh ? 1 : 0)
    }

    var group: DeadlineGroup? { (kitchen.open + kitchen.anytime).first { $0.taskKey == key } }

    /// The same number every time for this note: how its tape sits, how it scrunches up, how it burns.
    var seed: Int { PaperTone.seed(key) }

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
        let angle: Double = skewering ? 0 : (lifted || editing ? tilt * 0.3 : tilt)
        let mask: GestureMask = editing ? .subviews : (finishing ? .none : .all)
        // One click to write on it; press and drag to move it.
        let click = TapGesture().onEnded { begin(g) }
        return face(g)
            .frame(width: DeskWindows.notePaper.width, height: DeskWindows.notePaper.height)
            .overlay(alignment: .top) {
                // (Its end lifts a little under your pointer.)
                FlutteringTape(carrier: carrier, seed: seed, amount: hovering && !editing ? max(peel, 0.17) : peel)
            }
            .modifier(HeldSheet(carrier: carrier, scale: scale))
            .modifier(BurnAway(progress: burn, embers: true, seed: seed, slant: -0.3))
            .modifier(Crumpled(progress: crumple ? 1 : 0, paper: Color(hex: paper(g)), seed: seed))
            .modifier(Skewered(on: skewering))
            .rotationEffect(.degrees(angle))
            .contentShape(Rectangle())
            .gesture(moveGesture().exclusively(before: click), including: mask)
            .onChange(of: dragging) { _, down in if !down { putDown() } }
            .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
            .contextMenu { menu(g) }
            .popover(isPresented: $pickingDue, arrowEdge: .bottom) { duePicker }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onReceive(NotificationCenter.default.publisher(for: .listyDemoFinish)) { note in
                guard engine.demo, DeskWindows.firstNoteKey == key else { return }
                if note.userInfo?["burn"] as? Bool == true { burnIt(g) } else { finish(g) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .listyDemoWrite)) { _ in
                if engine.demo, DeskWindows.firstNoteKey == key { begin(g) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .listyDemoCarry)) { note in
                if engine.demo, DeskWindows.firstNoteKey == key { demoCarry(toSpike: note.userInfo?["spike"] as? Bool == true) }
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

    /// The color you picked for it, or its station's.
    func paper(_ g: DeadlineGroup) -> UInt32 {
        engine.manualTask(for: g)?.board?.paper ?? PostIt.paper(for: Rail.station(g, Stations.list(store.config)).color)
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
        return StickyFace(paper: paper(g), header: g.course ?? (mine == nil ? station.name : nil),
                          title: g.title, note: note, due: countdown, dueUrgent: !undated && due.timeIntervalSince(now) < 86_400,
                          cooking: completions.fired[g.taskKey] != nil, lifted: lifted,
                          editing: editing, text: $text, editHint: hint,
                          onSave: { save(g) }, titleWhileWriting: mine == nil, onDone: { finish(g) })
    }

    // MARK: Moving

    /// Press and drag: the glue gives, the tape peels back and the note bends and swings from your hand. Let go over the
    /// spike and it's done; anywhere else it's taped up right there.
    func moveGesture() -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .updating($dragging) { _, down, _ in down = true }
            .onChanged { _ in
                if !carrier.held { pickUp() }
                carrier.follow()
            }
            .onEnded { _ in putDown() }
    }

    func pickUp() {
        guard let w = window.window, !finishing else { return }
        Demo.log("drag note:" + key)
        home = DeskWindows.spot(ofNoteWindow: w.frame)
        Sounds.play(.peel)
        // In front of the other paper while you carry it.
        w.orderFrontRegardless()
        carrier.grab(window: w, jolt: PaperCarrier.glue)
        withAnimation(.spring(response: 0.24, dampingFraction: 0.72)) { lifted = true }
        withAnimation(.easeOut(duration: 0.24)) { peel = TapeSpot.held }
    }

    func putDown() {
        guard carrier.held, !finishing else { return }
        let mouse = carrier.pointer()
        Demo.log("dropped note:" + key)
        if Demo.isOn { Demo.log(carrier.everCut ? "note cut off while carried" : "note carried whole") }
        if let g = group, SpikeTrip.catches(mouse) {
            carrier.letGo()
            spikeIt(g)
            return
        }
        // Stuck up again by its tape; the rest of it flaps against the wall until it's still.
        carrier.letGo(hang: CGPoint(x: DeskWindows.notePaper.width / 2 + TapeSpot.shift(seed), y: 2))
        if let w = window.window {
            DeskPlaces.shared.set("note:" + key, DeskWindows.spot(ofNoteWindow: w.frame))
        }
        withAnimation(.spring(response: 0.26, dampingFraction: 0.7)) { lifted = false }
        // The tape rolls flat again, and your thumb presses it on.
        withAnimation(.easeInOut(duration: 0.2)) { peel = 0 }
        runAfter(0.15) {
            guard !carrier.held, !finishing else { return }
            Sounds.play(.stick)
            withAnimation(.easeOut(duration: 0.08)) { pressed = true }
            runAfter(0.09) { withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { pressed = false } }
        }
    }

    /// Demo screenshots and checks: a pretend hand picks it up near a corner, carries it around and puts it down, or
    /// carries it to the spike and lets go.
    func demoCarry(toSpike: Bool) {
        guard let w = window.window else { return }
        let start = NSPoint(x: w.frame.midX - 60, y: w.frame.midY + 70)
        if toSpike, let s = DeskWindows.spikeWindow {
            let end = NSPoint(x: s.frame.midX, y: s.frame.midY + 60)
            let began = CACurrentMediaTime()
            carrier.pointer = { PaperCarrier.path(from: start, to: end, arc: 40, part: (CACurrentMediaTime() - began) / 1.3) }
            pickUp()
            runAfter(1.6) { putDown() }
            return
        }
        let hand = DemoHand(start: start, mirrored: true)
        carrier.pointer = { hand.now }
        pickUp()
        runAfter(DemoHand.seconds) { putDown() }
        runAfter(DemoHand.seconds + 0.5) { carrier.pointer = { NSEvent.mouseLocation } }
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

    /// Done: the tape comes off and the note goes onto the spike. With no spike on the desktop it's scrunched up.
    func finish(_ g: DeadlineGroup) {
        guard !finishing else { return }
        if editing { save(g) }
        if SpikeTrip.open, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            spikeIt(g)
            return
        }
        finishing = true
        Sounds.play(.peel)
        withAnimation(.easeIn(duration: 0.18)) { peel = 1 }
        runAfter(0.13) {
            Sounds.play(.crumple)
            withAnimation(.easeIn(duration: Crumpled.seconds)) { crumple = true }
        }
        runAfter(0.17 + Crumpled.seconds) { done(g, spike: true) }
    }

    /// It flies to the spike, swinging as it goes, tips flat and is pushed down onto the pile, like a receipt.
    func spikeIt(_ g: DeadlineGroup) {
        guard !finishing, let w = window.window, let to = SpikeTrip.landing(for: w.frame.size, room: DeskWindows.noteRoom) else { return }
        finishing = true
        if peel < TapeSpot.held {
            // Straight off the wall: nobody has picked it up.
            home = DeskWindows.spot(ofNoteWindow: w.frame)
            Sounds.play(.peel)
        }
        w.orderFrontRegardless()
        SpikeAim.shared.set(true)
        withAnimation(.easeIn(duration: 0.18)) { peel = 1 }
        withAnimation(.spring(response: 0.24, dampingFraction: 0.72)) { lifted = true }
        let trip = SpikeTrip.flight(hypot(to.x - w.frame.minX, to.y - w.frame.minY))
        runAfter(max(0, trip.seconds - Skewered.seconds + 0.04)) {
            withAnimation(.easeIn(duration: Skewered.seconds)) { skewering = true }
        }
        carrier.fly(window: w, to: to, seconds: trip.seconds, arc: trip.arc) {
            SpikeAim.shared.set(false)
            runAfter(0.08) { done(g, spike: true) }
        }
    }

    /// Burn it instead: the lighter catches and it burns away from the bottom.
    func burnIt(_ g: DeadlineGroup) {
        guard !finishing else { return }
        if editing { save(g) }
        finishing = true
        carrier.stop()
        Sounds.play(.lighter)
        burn = 0.001
        runAfter(0.34) {
            Sounds.play(.burn)
            withAnimation(.easeIn(duration: 2.2)) { burn = 1 }
        }
        runAfter(2.7) { done(g, spike: false) }
    }

    private func done(_ g: DeadlineGroup, spike: Bool) {
        carrier.stop()
        let key = g.taskKey
        let place = home ?? DeskPlaces.shared.spot("note:" + key)
        if !completions.isDone(g) { completions.toggle(g, cal: store.calendar, spike: spike) }
        if engine.demo { Demo.log(spike ? "desk note done" : "desk note burned") }
        DeskUndo.shared.offer(g.title) { [completions] in
            // Back where it was.
            if let place { DeskPlaces.shared.set("note:" + key, place) }
            completions.undo(key)
        }
    }

    // MARK: Menu

    @ViewBuilder func menu(_ g: DeadlineGroup) -> some View {
        let mine = engine.manualTask(for: g)
        let cal = store.calendar
        let now = Date()
        let fmt = Fmt(tz: store.timeZone)
        Button { finish(g) } label: { Label("Done", systemImage: "checkmark") }
        Button { burnIt(g) } label: { Label("Burn it", systemImage: "flame.fill") }
        Button { begin(g) } label: { Label(mine != nil ? "Edit" : "Write on it", systemImage: "pencil") }
        Button { completions.toggleFire(g) } label: {
            Label(completions.fired[g.taskKey] == nil ? "Start cooking" : "Stop cooking", systemImage: "frying.pan")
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

    /// The steel bar, with a grip plate near the middle: hold it (or anywhere on the bar) and drag to move the rail.
    /// (With an odd number of tickets the middle one's ball is in the middle, so the plate sits in the gap beside it.)
    var bar: some View {
        let beside: CGFloat = fits == 1 ? 62 : (TicketView.width + RailStretch.gap) / 2
        return SteelRail(inset: 12, brackets: false)
            .padding(.vertical, 10)
            .overlay(RailGrip().offset(x: fits % 2 == 0 ? 0 : beside, y: -1.5))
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
        .padding(.top, -9)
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
        // (Their balls sit in the rail's groove.)
        .padding(.top, -19)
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

// MARK: - The spike on the desktop

struct DeskSpikeView: View {
    let window: WindowRef
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var completions: CompletionStore
    @EnvironmentObject var store: ConfigStore
    /// Whether you're holding paper over it.
    @ObservedObject private var aim = SpikeAim.shared
    @State private var dragStart: (mouse: NSPoint, origin: NSPoint)?

    var body: some View {
        let list = Stations.list(store.config)
        ZStack(alignment: .topLeading) {
            SpikeView(slips: completions.spike, stripe: { Rail.slipStripe($0, engine: engine, list: list) }, onBurned: { completions.burnSpike() })
                .overlay(alignment: .topLeading) { SpikeGlint(on: aim.on).position(x: SpikeView.rodX, y: SpikeView.tipY + 2) }
                // It leans up to meet paper held over it.
                .scaleEffect(aim.on ? 1.045 : 1, anchor: UnitPoint(x: SpikeView.rodX / SpikeView.size.width, y: SpikeView.baseY / SpikeView.size.height))
                .animation(.spring(response: 0.28, dampingFraction: 0.58), value: aim.on)
            // A handle over the base for moving the spike (nearly invisible, so it still catches the mouse).
            // (Narrow enough to leave the Burn button beside the base free.)
            Color.black.opacity(0.012)
                .frame(width: 84, height: 34)
                .contentShape(Rectangle())
                .position(x: SpikeView.rodX, y: SpikeView.size.height - 20)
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
                    Button { NotificationCenter.default.post(name: .listyBurnSpike, object: nil) } label: { Label("Burn now", systemImage: "flame.fill") }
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

    static let size = NSSize(width: 236, height: 76)

    /// Just below your pointer, on its screen, and beside the spike rather than on top of it.
    nonisolated static func place(size: NSSize, mouse: NSPoint, screen: NSRect, spike: NSRect?) -> NSPoint {
        var o = NSPoint(x: mouse.x - size.width / 2, y: mouse.y - size.height - 18)
        o.x = min(max(o.x, screen.minX + 6), screen.maxX - size.width - 6)
        o.y = min(max(o.y, screen.minY + 6), screen.maxY - size.height - 6)
        if let k = spike?.insetBy(dx: 22, dy: 0), k.intersects(NSRect(origin: o, size: size)) {
            let left = k.minX - size.width
            o.x = left >= screen.minX + 6 ? left : min(k.maxX, screen.maxX - size.width - 6)
        }
        return o
    }

    func offer(_ text: String, symbol: String = "checkmark", label: String = "Done", undo: @escaping @MainActor () -> Void) {
        close()
        action = undo
        let size = Self.size
        let mouse = NSEvent.mouseLocation
        let screen = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.screens.first)?.visibleFrame ?? DeskWindows.screen
        let spike = DeskWindows.spikeWindow
        let origin = Self.place(size: size, mouse: mouse, screen: screen, spike: spike?.isVisible == true ? spike?.frame : nil)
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
            guard let self, self.shown == id, let p = self.panel else { return }
            // Nobody took it back: it fades away.
            NSAnimationContext.runAnimationGroup { c in
                c.duration = 0.25
                p.animator().alphaValue = 0
            }
            runAfter(0.26) { [weak self] in if self?.shown == id { self?.close() } }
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
    /// It drops into place, a little crooked for a moment, like a slip someone has just put down.
    @State private var down = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
        .rotationEffect(.degrees(down || reduceMotion ? 0 : -3.5))
        .offset(y: down || reduceMotion ? 0 : -9)
        .opacity(down ? 1 : 0)
        .padding(8)
        .onAppear { withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.32, dampingFraction: 0.68)) { down = true } }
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
        if let w = near {
            let beside = DeskWindows.spot(ofNoteWindow: w.frame)
            spot = DeskSpot(x: beside.x - 40, y: beside.y - 40)
        }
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
    static let listyDemoCarryDesigned = Notification.Name("listyDemoCarryDesigned")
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
