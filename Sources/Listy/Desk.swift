import SwiftUI
import AppKit
import Combine
import QuartzCore

// Your tasks on your Mac's desktop (the "home screen"), behind your other windows:
// - Sticky notes: each task is a sticky note you can drag anywhere. Done burns it.
//   Or one lined note lists them all (ListNote.swift).
// - Rail: a rail with every task as a ticket. Done sends the ticket flying onto the spike.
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
        case .rail: return "Every task is an order ticket hanging on a rail."
        case .both: return "Your calendars on the rail, your own tasks as sticky notes."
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

    /// Your own task behind it. (Not for a school task, even one you'd also added yourself: its paper shows the school's words,
    /// and what you write there is your note on it.)
    @MainActor
    static func mine(_ g: DeadlineGroup, _ engine: SyncEngine) -> ManualTask? { isMine(g) ? engine.manualTask(for: g) : nil }

    /// Sticky notes: your own tasks, plus the next few from school (all of them if you like). With the rail too,
    /// only your own tasks (school tasks are on the rail).
    static func notes(_ all: [DeadlineGroup], config: Config) -> [DeadlineGroup] {
        guard config.taskNotesOnDesktop, config.deskView != .rail, config.notesStyle == .each else { return [] }
        let mine = all.filter { isMine($0) }
        if config.deskView == .both { return mine }
        let school = all.filter { !isMine($0) }
        let limit = config.deskNoteCount <= 0 ? school.count : min(config.deskNoteCount, school.count)
        return Array(school.prefix(limit)) + mine
    }

    /// The same tasks as one list: all of them, or with the rail too only your own.
    static func list(_ all: [DeadlineGroup], config: Config) -> [DeadlineGroup] {
        guard config.hasDeskList else { return [] }
        return config.deskView == .both ? all.filter { isMine($0) } : all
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

    /// "Delete everything" forgets these too. (They're kept in memory as well, or the next one you moved would bring them all
    /// back.)
    func forget() {
        loaded = true
        spots = [:]
        guard !Demo.isOn else { return }
        UserDefaults.standard.removeObject(forKey: key)
    }

    private func save() {
        // The demo starts from the same places every time, so it keeps them in memory only.
        guard !Demo.isOn, let data = try? JSONEncoder().encode(spots) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    /// The rail's place, how long you've pulled it, and how many rails hang under each other.
    func setRail(_ frame: NSRect, rows: Int? = nil) {
        load()
        spots["rail"] = DeskSpot(x: Double(frame.minX), y: Double(frame.minY))
        spots["rail:size"] = DeskSpot(x: Double(frame.width), y: Double(frame.height))
        if let rows { spots["rail:rows"] = DeskSpot(x: Double(rows), y: 0) }
        save()
    }

    /// Another rail hung under the others, or one taken off. (While the rail waits here because its own screen is unplugged,
    /// its own place is kept: only how many there are changes.)
    func hung(_ frame: NSRect, rows: Int) {
        guard DeskWindows.railIsHome == false else { return setRail(frame, rows: rows) }
        set("rail:rows", DeskSpot(x: Double(rows), y: 0))
    }

    /// How many rails you've hung. (`--demo-rails 2`: in the demo, this many.)
    var railRows: Int {
        if Demo.isOn, let n = Demo.argument("--demo-rails").flatMap(Int.init) { return max(1, min(RailStretch.mostEver, n)) }
        return Int(max(1, min(Double(RailStretch.mostEver), spot("rail:rows")?.x ?? 1)))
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

    /// The tasks whose notes have a place of their own.
    var placedNotes: [String] {
        load()
        return spots.keys.filter { $0.hasPrefix("note:") }.map { String($0.dropFirst(5)) }
    }

    /// A task goes by another key from now on, and its note stays where you put it.
    func follow(note old: String, to new: String) {
        load()
        guard old != new, let place = spots.removeValue(forKey: "note:" + old) else { return }
        if spots["note:" + new] == nil { spots["note:" + new] = place }
        save()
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

// MARK: - Within reach

/// Paper on the desktop is behind the menu bar and the Dock. What you hold it by has to stay where the mouse gets at it: a rail
/// that was let go behind the menu bar couldn't be caught again, not even after opening Listy anew. (No windows here, so it can
/// be tested.)
enum DeskReach {
    /// A screen: all of it, and the part the menu bar and the Dock leave free.
    struct Place {
        let whole: NSRect
        let free: NSRect
    }

    /// How much of a long handle is enough to catch it by.
    static let enough: CGFloat = 120

    @MainActor
    static var places: [Place] { NSScreen.screens.map { Place(whole: $0.frame, free: $0.visibleFrame) } }

    /// Your screens as they are now: when that changes, all paper is put where it belongs again. (Not when only the Dock does.)
    @MainActor
    static var screens: [NSRect] { NSScreen.screens.map(\.frame) }

    /// The shortest way back to where it can be caught, or nil when it can be already.
    static func back(_ handle: NSRect, on places: [Place]) -> CGVector? {
        guard !places.contains(where: { step(handle, into: $0.free) == .zero }) else { return nil }
        // The screen most of it is on, or else the nearest one.
        func share(_ p: Place) -> CGFloat {
            let both = p.whole.intersection(handle)
            return both.isNull ? 0 : both.width * both.height
        }
        func far(_ p: Place) -> CGFloat {
            hypot(max(p.whole.minX - handle.midX, 0, handle.midX - p.whole.maxX), max(p.whole.minY - handle.midY, 0, handle.midY - p.whole.maxY))
        }
        let on = places.max { a, b in (share(a), -far(a)) < (share(b), -far(b)) }
        return on.map { step(handle, into: $0.free) }
    }

    /// Up or down until all of its height is in there, and sideways until enough of its length is.
    private static func step(_ h: NSRect, into free: NSRect) -> CGVector {
        var by = CGVector.zero
        if h.maxY > free.maxY || h.height > free.height {
            by.dy = free.maxY - h.maxY
        } else if h.minY < free.minY {
            by.dy = free.minY - h.minY
        }
        let need = min(h.width, enough, free.width)
        if h.minX > free.maxX - need {
            by.dx = free.maxX - need - h.minX
        } else if h.maxX < free.minX + need {
            by.dx = free.minX + need - h.maxX
        }
        return by
    }

    /// A window that's held by `handle` (from its bottom-left corner, y going up), moved back if it has to be.
    static func frame(_ window: NSRect, handle: NSRect, on places: [Place]) -> NSRect {
        guard let by = back(handle.offsetBy(dx: window.minX, dy: window.minY), on: places) else { return window }
        return window.offsetBy(dx: by.dx, dy: by.dy)
    }
}

// MARK: - A screen that isn't there now

/// Paper whose own place is on a screen that isn't there now (unplugged, or the lid is shut). It waits on another screen and
/// goes home when its own is back: its place isn't forgotten, unless you put it somewhere else meanwhile. (No windows here, so
/// it can be tested.)
struct PaperAway {
    enum Step { case stay, borrow, home }
    /// What's waiting on another screen, by the name its place is saved under.
    private(set) var ids: Set<String> = []

    /// It's put up for the first time. `home`: whether its own place is on a screen (nil when it has none).
    mutating func opens(_ id: String, home: Bool?) {
        if home == false { ids.insert(id) } else { ids.remove(id) }
    }

    /// The screens have changed: whether it stays, goes to a free place on a screen that's there, or goes home. `seen`: whether
    /// its window is on a screen now. (macOS moves the windows of a screen that's gone by itself, and may leave them half off
    /// the other one, so the first time that isn't enough.)
    mutating func step(_ id: String, home: Bool?, seen: Bool) -> Step {
        guard let home else { return seen ? .stay : .borrow }
        guard home else {
            let first = ids.insert(id).inserted
            return seen && !first ? .stay : .borrow
        }
        let waited = ids.remove(id) != nil
        return waited || !seen ? .home : .stay
    }

    func isAway(_ id: String) -> Bool { ids.contains(id) }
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
    static let railHeight: CGFloat = RailStretch.one
    /// A note made from the menu bar or another note: it opens ready to type in.
    static var editOnOpen: Set<String> = []
    /// The same for the list: it opens with its last line ready to write a new task on.
    static var writeOnList = false
    /// The first note, for demo screenshots of Done.
    static var firstNoteKey: String?
    /// The spike's window, where receipts from the printer can be dropped.
    static weak var spikeWindow: NSWindow?
    private static weak var up: DeskWindows?

    /// Where a task's note is now, also when you never moved it. (Nil when there's none on the desktop.)
    static func place(ofNote key: String) -> DeskSpot? {
        DeskPlaces.shared.spot("note:" + key) ?? up?.notes[key].map { spot(ofNoteWindow: $0.frame) }
    }

    private var notes: [String: NotePanel] = [:]
    /// The one lined note, in place of those.
    private var list: NotePanel?
    private var rail: NotePanel?
    private var spike: NotePanel?
    /// The notes that were there when Listy opened are up; any after that are new, so they're taped up as you watch.
    private var settled = false
    private var away = PaperAway()
    /// Where paper you never moved went when it came up, by the name a place would be saved under.
    private var first: [String: DeskSpot] = [:]
    /// The screens when it was last looked at.
    private var were = DeskReach.screens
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
        Self.up = self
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
        for (_, p) in notes { throwAway(p) }
        notes = [:]
        throwAway(list)
        list = nil
        throwAway(rail)
        rail = nil
        throwAway(spike)
        spike = nil
        Self.spikeWindow = nil
        settled = false
        away = PaperAway()
        first = [:]
    }

    /// A window that won't be used again goes with everything in it.
    private func throwAway(_ p: NotePanel?) {
        p?.discard()
        p?.contentView = nil
    }

    /// After a screen is unplugged or changes size, anything no longer on a screen comes where it can be seen. It goes back to
    /// its own place when that's on a screen again. What doesn't fit for now isn't saved: a game that makes the screen smaller
    /// for a while mustn't leave you with a shorter rail. And macOS moves windows around by itself when the screens change, so
    /// then all of it is put in its place again. (`changed`: whether they did. The tests say so themselves.)
    func rescue(changed: Bool? = nil) {
        let now = DeskReach.screens, changed = changed ?? (now != were)
        were = now
        for (key, p) in notes {
            let own = DeskPlaces.shared.spot("note:" + key) ?? first["note:" + key]
            let home = own.map { Self.onScreen($0, size: Self.noteWindow) != nil }
            let seen = !changed && Self.onScreen(Self.spot(ofNoteWindow: p.frame), size: Self.noteWindow) != nil
            let to: NSPoint
            switch away.step("note:" + key, home: home, seen: seen) {
            case .stay: continue
            case .borrow: to = freeOrigin(ignoring: key)
            case .home: to = own.map { NSPoint(x: $0.x, y: $0.y) } ?? freeOrigin(ignoring: key)
            }
            p.setFrame(Self.noteWindowFrame(NSRect(origin: to, size: Self.noteWindow)), display: true)
        }
        if let l = list { rescue(list: l, changed: changed) }
        if let r = rail { rescue(rail: r, changed: changed) }
        if let sp = spike { rescue(spike: sp, changed: changed) }
    }

    private func rescue(list l: NotePanel, changed: Bool) {
        let own = DeskPlaces.shared.spot(DeskListView.place) ?? first[DeskListView.place]
        let seen = !changed && Self.isOnScreen(list: Self.spot(ofList: l.frame))
        switch away.step(DeskListView.place, home: own.map(Self.isOnScreen(list:)), seen: seen) {
        case .stay: break
        case .borrow: l.setFrame(Self.listFrame(freeListSpot(ignoring: l)), display: true)
        case .home: l.setFrame(Self.listFrame(own ?? freeListSpot(ignoring: l)), display: true)
        }
    }

    private func rescue(rail r: NotePanel, changed: Bool) {
        // (Only the top rail has to show; the rest of a tall window may hang below the screen.)
        let top = Self.topRail(r.frame)
        let seen = !changed && Self.onScreen(DeskSpot(x: Double(top.minX), y: Double(top.minY)), size: top.size) != nil
        let step = away.step("rail", home: Self.railIsHome, seen: seen)
        let to: NSRect
        let rows: Int
        switch step {
        case .stay, .borrow:
            // (A lost one comes back on the screen with the menu bar.)
            let on = step == .borrow ? Self.screen : (r.screen?.visibleFrame ?? Self.screen)
            rows = min(DeskPlaces.shared.railRows, RailStretch.most(on: on))
            to = Self.caught(rail: RailStretch.stacked(step == .borrow ? Self.railFrame() : RailStretch.within(top, screen: on), rows: rows, screen: on))
        case .home:
            to = Self.savedRail()
            rows = min(DeskPlaces.shared.railRows, RailStretch.most(on: Self.freeScreen(of: to)))
        }
        guard to != r.frame else { return }
        r.setFrame(to, display: true)
        r.room.bottom = RailStretch.below(rows: rows)
        // (How many you've hung stays as it was, and so do its length and its place: they come back with a screen they fit on.)
        NotificationCenter.default.post(name: .listyRailRows, object: nil, userInfo: ["rows": rows])
    }

    private func rescue(spike sp: NotePanel, changed: Bool) {
        let own = DeskPlaces.shared.spot("spike"), size = sp.frame.size
        let seen = !changed && Self.onScreen(DeskSpot(x: Double(sp.frame.minX), y: Double(sp.frame.minY)), size: size) != nil
        let step = away.step("spike", home: own.map { Self.onScreen($0, size: size) != nil }, seen: seen)
        var to = sp.frame
        switch step {
        case .stay: break
        case .borrow: to.origin = Self.spikeOrigin()
        case .home: to.origin = own.map { NSPoint(x: $0.x, y: $0.y) } ?? Self.spikeOrigin()
        }
        to = Self.caught(spike: to)
        guard to != sp.frame else { return }
        sp.setFrameOrigin(to.origin)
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
        // (Only once all your tasks have been read: before that, or while a calendar can't be, they'd look gone. Those on hold
        // aren't gone either.)
        if engine.lastSync != nil, engine.problem == nil {
            DeskPlaces.shared.prune(keeping: Set((engine.groups + engine.anytime).map { "note:" + $0.taskKey }))
        }
        for (key, panel) in notes where !keys.contains(key) {
            throwAway(panel)
            notes[key] = nil
            first["note:" + key] = nil
        }
        // (What goes away goes first, so its place is free for what comes.)
        if !cfg.hasDeskList, let l = list {
            throwAway(l)
            list = nil
            first[DeskListView.place] = nil
        }
        for g in wanted where notes[g.taskKey] == nil {
            openNote(g, fresh: settled)
        }
        settled = settled || !wanted.isEmpty || !on

        if cfg.hasDeskList, list == nil { openList() }

        let wantRail = on && cfg.deskView != .notes
        if wantRail {
            if rail == nil { openRail() }
        } else if let r = rail {
            throwAway(r)
            rail = nil
        }

        // The spike belongs to the rail: done tickets go on it. The receipt printer's receipts get spiked too.
        if wantRail || cfg.deskPrinter {
            if spike == nil { openSpike() }
        } else if let s = spike {
            throwAway(s)
            spike = nil
        }
        Self.spikeWindow = spike
    }

    // MARK: Places

    /// The screen with the menu bar (NSScreen.main is whichever screen has the active window, which moves around).
    static var screen: NSRect { (NSScreen.screens.first ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900) }

    static var noteWindow: NSSize { NSSize(width: noteArea.width + margin * 2, height: noteArea.height + margin * 2) }

    /// Where note `index` goes the first time: in rows from the top right, a little off the grid like notes put up
    /// by hand. When the right side is full, the next ones pile on a little lower and to the left, and at the edge of the screen
    /// from the top again: with its ✓ behind the Dock, a note couldn't be ticked.
    static func noteOrigin(index: Int, on screen: NSRect? = nil) -> NSPoint {
        let s = screen ?? Self.screen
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
        let x = s.maxX + 18 - margin - (col + 1) * w + jx, y = s.maxY + 10 - margin - (row + 1) * h + jy
        // How far its paper can go from there.
        let left = x + noteInset.width - s.minX - 8, down = y + noteInset.height - s.minY - 8
        return NSPoint(x: x - (pile * 24).truncatingRemainder(dividingBy: max(24, left)), y: y - (pile * 20).truncatingRemainder(dividingBy: max(20, down)))
    }

    /// The list's window, from where its paper's top left corner is, and back. (Its window has room for the longest list; the
    /// paper hangs from the top of it.)
    static func listFrame(_ spot: DeskSpot) -> NSRect {
        let size = NSSize(width: ListLayout.width + noteRoom.width * 2, height: ListLayout.tallest + noteRoom.height * 2)
        return NSRect(x: CGFloat(spot.x) - noteRoom.width, y: CGFloat(spot.y) + noteRoom.height - size.height, width: size.width, height: size.height)
    }

    static func spot(ofList window: NSRect) -> DeskSpot {
        DeskSpot(x: Double(window.minX + noteRoom.width), y: Double(window.maxY - noteRoom.height))
    }

    /// Whether enough of the list would be on one of your screens there.
    static func isOnScreen(list spot: DeskSpot) -> Bool {
        let size = NSSize(width: ListLayout.width, height: ListLayout.height(0))
        return onScreen(DeskSpot(x: spot.x, y: spot.y - Double(size.height)), size: size) != nil
    }

    /// Where the rail goes the first time: along the bottom, as many whole tickets as sit comfortably (three to five).
    /// (Of the screen with the menu bar, unless it's on another one.)
    static func railFrame(on other: NSRect? = nil) -> NSRect {
        let s = other ?? screen
        let room = max(RailStretch.length(tickets: 3), min(s.width - 260, RailStretch.length(tickets: 5)))
        let width = min(s.width, RailStretch.length(tickets: RailStretch.fits(room)))
        return NSRect(x: s.minX + max(0, (s.width - width) / 2 - 80), y: s.minY + 8, width: width, height: railHeight)
    }

    /// The top rail's part of the rail's window.
    static func topRail(_ window: NSRect) -> NSRect {
        NSRect(x: window.minX, y: window.maxY - railHeight, width: window.width, height: railHeight)
    }

    /// Whether the place you left the rail in is on one of your screens. (Nil when you never moved it.)
    static var railIsHome: Bool? {
        let places = DeskPlaces.shared
        guard let spot = places.spot("rail") else { return nil }
        let size = places.spot("rail:size")
        // (Its top rail, like in `savedRail`.)
        let top = spot.y + (size?.y ?? Double(railHeight))
        let width = size.map { max(RailStretch.least, CGFloat($0.x)) } ?? railFrame().width
        return onScreen(DeskSpot(x: spot.x, y: top - Double(railHeight)), size: NSSize(width: width, height: railHeight)) != nil
    }

    /// The free part of the screen something is on, or of the one with the menu bar.
    static func freeScreen(of frame: NSRect) -> NSRect {
        NSScreen.screens.map(\.visibleFrame).first { $0.intersects(frame) } ?? screen
    }

    /// The rail as you left it (its place, how long you'd pulled it, how many there are), or its usual place.
    static func savedRail() -> NSRect {
        let usual = railFrame()
        let places = DeskPlaces.shared
        var frame = usual
        if let size = places.spot("rail:size") { frame.size.width = max(RailStretch.least, CGFloat(size.x)) }
        if let spot = places.spot("rail") {
            // Its top edge is what stays put, however many rails hang below.
            let top = CGFloat(spot.y) + CGFloat(places.spot("rail:size")?.y ?? Double(railHeight))
            let one = NSSize(width: frame.width, height: railHeight)
            if let origin = onScreen(DeskSpot(x: spot.x, y: Double(top - railHeight)), size: one) { frame.origin = origin } else { frame = usual }
        }
        let on = freeScreen(of: frame)
        return caught(rail: RailStretch.stacked(RailStretch.within(frame, screen: on), rows: min(places.railRows, RailStretch.most(on: on)), screen: on))
    }

    /// The rail's window, with its top bar where you can catch it.
    static func caught(rail f: NSRect, on places: [DeskReach.Place]? = nil) -> NSRect {
        // (Not the first few points, above the bar.)
        let handle = NSRect(x: 0, y: f.height - RailStretch.grasp, width: f.width, height: RailStretch.grasp - 8)
        return DeskReach.frame(f, handle: handle, on: places ?? DeskReach.places)
    }

    /// The spike's window, with its base where you can catch it.
    static func caught(spike f: NSRect, on places: [DeskReach.Place]? = nil) -> NSRect {
        DeskReach.frame(f, handle: spikeBase, on: places ?? DeskReach.places)
    }

    /// Where the spike is held, in its window (y going up).
    static let spikeBase = NSRect(x: spikeMargin + SpikeView.rodX - 42, y: spikeMargin + 3, width: 84, height: 34)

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
        p.level = DeskLevel.paper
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
        let others = notes.filter { $0.key != skip }.map { Self.spot(ofNoteWindow: $0.value.frame) }
        return Self.pileOrigin(among: others.map { NSPoint(x: $0.x, y: $0.y) })
    }

    /// With every place taken they pile up. Never one exactly on another, or you'd only see the top one.
    static func pileOrigin(among notes: [NSPoint], on screen: NSRect? = nil) -> NSPoint {
        let screen = screen ?? Self.screen
        let spots = (notes.count..<notes.count + 200).lazy.map { noteOrigin(index: $0, on: screen) }
        return spots.first { s in !notes.contains { hypot($0.x - s.x, $0.y - s.y) < 16 } } ?? noteOrigin(index: notes.count, on: screen)
    }

    private func openNote(_ g: DeadlineGroup, fresh: Bool = false) {
        let size = Self.noteWindow
        let mine = engine.manualTask(for: g)
        let place = "note:" + g.taskKey
        if DeskPlaces.shared.spot(place) == nil, let first = mine?.desk { DeskPlaces.shared.set(place, first) }
        let saved = DeskPlaces.shared.spot(place), home = Self.onScreen(saved, size: size)
        away.opens(place, home: saved == nil ? nil : home != nil)
        let origin = home ?? freeOrigin()
        if saved == nil { first[place] = DeskSpot(x: Double(origin.x), y: Double(origin.y)) }
        let p = panel(Self.noteWindowFrame(NSRect(origin: origin, size: size)), title: "Listy note: \(g.title)")
        p.room = NSEdgeInsets(top: Self.noteRoom.height, left: Self.noteRoom.width, bottom: Self.noteRoom.height, right: Self.noteRoom.width)
        let ref = WindowRef()
        ref.window = p
        p.handle = ref
        p.contentView = DeskHosting(rootView: wrap(AnyView(DeskNoteView(key: g.taskKey, window: ref, fresh: fresh))))
        p.orderFrontRegardless()
        notes[g.taskKey] = p
    }

    /// The first spot (top right first) where the list doesn't cover other paper or sit under a widget.
    private func freeListSpot(ignoring skip: NSWindow? = nil) -> DeskSpot {
        let taken = NotePanel.taken(except: skip), widgets = DeskWidgets.frames(), on = Self.screen
        let size = NSSize(width: ListLayout.width, height: ListLayout.height(ListLayout.most / 2))
        let spots = (0..<40).map { i -> DeskSpot in
            let o = Self.noteOrigin(index: i)
            return DeskSpot(x: Double(o.x + Self.noteInset.width - (ListLayout.width - Self.notePaper.width)),
                            y: Double(o.y + Self.noteInset.height + Self.notePaper.height))
        }
        return spots.first { s in
            let paper = NSRect(x: CGFloat(s.x), y: CGFloat(s.y) - size.height, width: size.width, height: size.height)
            return paper.minY >= on.minY && paper.minX >= on.minX && !NotePanel.covers(paper, taken) && !DeskWidgets.covered(paper, by: widgets)
        } ?? spots[0]
    }

    private func openList() {
        let saved = DeskPlaces.shared.spot(DeskListView.place), home = saved.map(Self.isOnScreen(list:))
        away.opens(DeskListView.place, home: home)
        let spot = (home == true ? saved : nil) ?? freeListSpot()
        if saved == nil { first[DeskListView.place] = spot }
        let p = panel(Self.listFrame(spot), title: "Listy list")
        p.room = NSEdgeInsets(top: Self.noteRoom.height, left: Self.noteRoom.width, bottom: Self.noteRoom.height, right: Self.noteRoom.width)
        let ref = WindowRef()
        ref.window = p
        p.handle = ref
        p.contentView = DeskHosting(rootView: wrap(AnyView(DeskListView(window: ref))))
        p.orderFrontRegardless()
        list = p
    }

    private func openRail() {
        away.opens("rail", home: Self.railIsHome)
        let p = panel(Self.savedRail(), title: "Listy rail")
        // (Most tickets are about this long; the rest of its window is room for longer ones, and to swing.)
        p.room.bottom = RailStretch.below(rows: min(DeskPlaces.shared.railRows, RailStretch.most(on: p.screen?.visibleFrame ?? Self.screen)))
        let ref = WindowRef()
        ref.window = p
        p.handle = ref
        p.contentView = DeskHosting(rootView: wrap(AnyView(DeskRailView(window: ref))))
        p.orderFrontRegardless()
        rail = p
    }

    private func openSpike() {
        let size = NSSize(width: SpikeView.size.width + Self.spikeMargin * 2, height: SpikeView.size.height + Self.spikeMargin * 2)
        let saved = DeskPlaces.shared.spot("spike"), home = Self.onScreen(saved, size: size)
        away.opens("spike", home: saved == nil ? nil : home != nil)
        let origin = home ?? Self.spikeOrigin()
        let p = panel(Self.caught(spike: NSRect(origin: origin, size: size)), title: "Listy spike")
        let ref = WindowRef()
        ref.window = p
        p.handle = ref
        p.contentView = DeskHosting(rootView: wrap(AnyView(DeskSpikeView(window: ref))))
        p.orderFrontRegardless()
        spike = p
    }
}

/// Desktop windows sit behind everything and are never the active window, so the first click has to count:
/// Done, a checkbox or a drag works on the first click instead of only waking the window up.
final class DeskHosting<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Once it's in a window, only Listy decides how big that is. Left to itself, SwiftUI makes the window bigger when something
    /// on the paper needs more room, in the middle of macOS laying it out. When Listy then makes it what it should be, the two go
    /// on like that until macOS gives up with an exception, and Listy doesn't get over that: it stood still or crashed later on.
    override func viewWillMove(toWindow window: NSWindow?) {
        if window != nil { sizingOptions = [] }
        super.viewWillMove(toWindow: window)
    }

    /// The right-click menu that's open, with what SwiftUI made it from: its items only know weakly what they do.
    private var shown: (menu: NSMenu, from: NSMenu, doing: [AnyObject])?

    /// SwiftUI builds a menu anew whenever something on the paper is drawn again, also while it's open, and then the menu inside it
    /// that you're in closes under the pointer. (The printer's did each time its clock went on.) So what opens is a copy, which
    /// stays as it is.
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let made = super.menu(for: event) else { return nil }
        guard let menu = made.copy() as? NSMenu else { return made }
        shown = (menu, made, Self.doing(made))
        return menu
    }

    /// The menu of what you right-click opens from here. On macOS 27, once a ticket's "···" menu has been open, SwiftUI keeps every
    /// right-click on that paper to itself and opens nothing any more. (It still knows the menu: Control-click, which macOS asks
    /// for by itself, went on working.)
    override func rightMouseDown(with event: NSEvent) {
        guard let menu = menu(for: event) else { return super.rightMouseDown(with: event) }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    override func didCloseMenu(_ menu: NSMenu, with event: NSEvent?) {
        super.didCloseMenu(menu, with: event)
        // (What you picked is done after this.)
        runAfter(1) { [weak self] in if self?.shown?.menu === menu { self?.shown = nil } }
    }

    private static func doing(_ menu: NSMenu) -> [AnyObject] {
        menu.items.flatMap { (i: NSMenuItem) -> [AnyObject] in (i.target.map { [$0] } ?? []) + (i.submenu.map(doing) ?? []) }
    }
}

/// The same for what's in a scroll view. That's a view of its own inside the window, and it would keep the first click on
/// anything but a button for waking the window up.
struct FirstClickCounts: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.allowsWindowActivationEvents(true)
        } else {
            content
        }
    }
}

// MARK: - Moving a desktop window

/// Moves a window with the mouse. The window follows the pointer exactly (no drift), and the place is saved
/// when you let go. (Let go behind the menu bar or the Dock, it slides back to where you can catch it: `caught`.)
struct WindowDrag {
    let window: WindowRef
    let place: String
    var caught: @MainActor (NSRect) -> NSRect = { $0 }

    @MainActor
    func changed(_ start: inout (mouse: NSPoint, origin: NSPoint)?) {
        guard let w = window.window else { return }
        let mouse = NSEvent.mouseLocation
        if start == nil {
            w.stopSliding()
            start = (w.tookHold ?? mouse, w.frame.origin)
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
        let to = caught(w.frame)
        DeskPlaces.shared.set(place, DeskSpot(x: Double(to.minX), y: Double(to.minY)))
        w.slide(to: to)
    }
}

extension NSWindow {
    /// Slides there. With Reduce Motion, or when it also changes height, it goes there at once.
    func slide(to frame: NSRect) {
        guard self.frame != frame else { return }
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, self.frame.height == frame.height else {
            setFrame(frame, display: true)
            return
        }
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.28
            c.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            self.animator().setFrame(frame, display: true)
        }
    }

    /// Caught again while it was still sliding: it stops where it is.
    func stopSliding() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0
            self.animator().setFrame(self.frame, display: true)
        }
    }
}

// MARK: - A task as a note on the desktop

struct DeskNoteView: View {
    let key: String
    let window: WindowRef
    /// Just put up (not one that was there when Listy opened): it's taped up as you watch.
    let fresh: Bool
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var completions: CompletionStore
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var kitchen: Kitchen

    @State private var editing = false
    @State private var text = ""
    /// What was on it when you started writing.
    @State private var wrote = ""
    @State private var hovering = false
    @State private var lifted = false
    @State private var pressed = false
    /// Done: it burns away (0 whole, 1 gone).
    @State private var burn: CGFloat = 0
    @State private var finishing = false
    /// Carries the note: its window follows your hand and the paper bends and swings from where you hold it.
    @State private var carrier: PaperCarrier
    /// Whether its tape is off the wall: 0 pressed on, 1 off (it stays on the note).
    @State private var peel: CGFloat
    /// Whether the mouse is down on it. (It goes back to false even if the drag is cut short.)
    @GestureState private var dragging = false
    /// Where it was when it burned, for Undo.
    @State private var home: DeskSpot?
    @State private var pickingDue = false
    @State private var dueDraft = Date()
    /// What the bubble showed first, or what's been saved from it.
    @State private var dueWas = Date()

    init(key: String, window: WindowRef, fresh: Bool = false) {
        self.key = key
        self.window = window
        self.fresh = fresh
        let c = PaperCarrier(paper: DeskWindows.notePaper, room: DeskWindows.noteRoom, lean: PaperSwing.noteLean, curl: PaperSwing.noteCurl)
        c.tilt = Self.tilt(key)
        // Room for the lifted shadow, and for how much bigger it looks in your hand.
        c.keep = 20
        _carrier = State(initialValue: c)
        _peel = State(initialValue: fresh ? 1 : 0)
        _lifted = State(initialValue: fresh)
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
        let angle: Double = lifted || editing ? tilt * 0.3 : tilt
        let mask: GestureMask = editing ? .subviews : (finishing ? .none : .all)
        // One click to write on it; press and drag to move it.
        let click = TapGesture().onEnded { begin(g) }
        return face(g)
            .frame(width: DeskWindows.notePaper.width, height: DeskWindows.notePaper.height)
            .overlay(alignment: .top) {
                // (If you peel it, its end lifts a little under your pointer.)
                CarriedTape(carrier: carrier, seed: seed, lift: hovering && !editing ? max(peel, way.hover) : peel, way: way)
            }
            .modifier(HeldSheet(carrier: carrier, scale: scale))
            .modifier(BurnAway(progress: burn, embers: true, seed: seed, slant: -0.3))
            .rotationEffect(.degrees(angle))
            .contentShape(Rectangle())
            .gesture(moveGesture().exclusively(before: click), including: mask)
            .onChange(of: dragging) { _, down in if !down { putDown() } }
            .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
            .contextMenu { menu(g) }
            .bubble($pickingDue, save: saveDue, drop: { dueDraft = dueWas }) { duePicker }
            // (macOS's own calendar lies over the ✓. So a day you've picked is kept when you click away too, only not with Esc.)
            .onChange(of: pickingDue) { _, up in if !up, dueDraft != dueWas { CardState.move(key, to: dueDraft) } }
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
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { notice in
                if editing, window.sent(notice) { save(g) }
            }
            // A sync took it off the desktop, or Listy is closing: what you wrote is kept, and what burns is done.
            .onDisappear { save(g) }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                if finishing { done(g) } else { save(g) }
            }
            .onAppear {
                if fresh, peel > 0 {
                    // The paper comes down onto the wall with its tape.
                    withAnimation(.easeOut(duration: 0.34).delay(0.12)) {
                        peel = 0
                        lifted = false
                    }
                }
                if DeskWindows.editOnOpen.remove(key) != nil {
                    text = ""
                    wrote = ""
                    editing = true
                    (window.window as? NotePanel)?.write()
                }
            }
    }

    /// The color you picked for it, or its station's.
    func paper(_ g: DeadlineGroup) -> UInt32 {
        engine.manualTask(for: g)?.board?.paper ?? PostIt.paper(for: Rail.station(g, Stations.list(store.config)).color)
    }

    func face(_ g: DeadlineGroup) -> some View {
        let now = Date()
        let mine = DeskPick.mine(g, engine)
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

    /// How its tape comes off the wall.
    var way: TapeWay { store.config.tapeWay }

    /// Press and drag: the note and its tape come off the wall together, bending and swinging from your hand.
    /// Let go and it's taped up right there.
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
        // In front of the other paper while you carry it.
        w.orderFrontRegardless()
        carrier.grab(window: w, from: w.tookHold, jolt: way.jolt, clings: way.peels) {
            Sounds.play(.peel)
            peel = TapeSpot.held
        }
        withAnimation(.spring(response: 0.24, dampingFraction: 0.72)) { lifted = true }
    }

    func putDown() {
        guard carrier.held, !finishing else { return }
        Demo.log("dropped note:" + key)
        if Demo.isOn { Demo.log(carrier.everCut ? "note cut off while carried" : "note carried whole") }
        let cameOff = peel > 0.01
        // Stuck up again by its tape; the rest of it flaps against the wall until it's still.
        carrier.letGo(hang: CGPoint(x: DeskWindows.notePaper.width / 2 + TapeSpot.shift(seed), y: 2))
        if let w = window.window {
            DeskPlaces.shared.set("note:" + key, DeskWindows.spot(ofNoteWindow: w.frame))
        }
        withAnimation(.spring(response: 0.26, dampingFraction: 0.7)) { lifted = false }
        // The tape goes flat against the wall, and your thumb presses it on.
        withAnimation(.easeInOut(duration: 0.16)) { peel = 0 }
        guard cameOff else { return }
        runAfter(0.13) {
            guard !carrier.held, !finishing else { return }
            Sounds.play(.stick)
            withAnimation(.easeOut(duration: 0.08)) { pressed = true }
            runAfter(0.09) { withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { pressed = false } }
        }
    }

    /// Demo screenshots and checks: a pretend hand picks it up near a corner, carries it around and puts it down.
    func demoCarry() {
        guard let w = window.window else { return }
        let start = NSPoint(x: w.frame.midX - 60, y: w.frame.midY + 70)
        let hand = DemoHand(start: start, mirrored: true)
        carrier.pointer = { hand.now }
        pickUp()
        runAfter(DemoHand.seconds) { putDown() }
        runAfter(DemoHand.seconds + 0.5) { carrier.pointer = { NSEvent.mouseLocation } }
    }

    // MARK: Writing on it

    func begin(_ g: DeadlineGroup) {
        guard !editing else { return }
        if let t = DeskPick.mine(g, engine) {
            text = BoardText.join(title: t.title, note: t.note)
        } else {
            text = completions.note(g) ?? ""
        }
        wrote = text
        editing = true
        window.window?.makeKey()
        if engine.demo { Demo.log("desk note writing") }
    }

    func save(_ g: DeadlineGroup) {
        guard editing else { return }
        editing = false
        (window.window as? NotePanel)?.wrote()
        guard let t = DeskPick.mine(g, engine) else {
            // A task from school: what you write is your note on it (the title stays as your school wrote it). Nothing changed
            // is nothing to keep: it may say something else by now, written on your other Mac. (And one of your own that isn't
            // there any more was deleted.)
            guard !DeskPick.isMine(g), text != wrote else { return }
            let n = text.trimmingCharacters(in: .whitespacesAndNewlines)
            completions.setNote(g, n.isEmpty ? nil : n)
            return
        }
        guard let new = TaskNotes.written(text, on: t, engine: engine, store: store) else {
            // A brand-new note left empty goes away; an emptied note keeps its old words.
            if TaskNotes.isBlank(t) { engine.deleteManual(id: t.id) }
            return
        }
        guard text != wrote else { return }
        guard t.title != new.title || (t.note ?? "") != (new.note ?? "") else { return }
        // (One that says it repeats goes by another name from now on. Its note stays where it is.)
        let name = TaskDates.key(new, stations: Stations.list(store.config), cal: store.calendar)
        if name != key, let place = DeskWindows.place(ofNote: key) { DeskPlaces.shared.set("note:" + name, place) }
        engine.saveManual(new)
    }

    // MARK: Done

    /// Done: the lighter catches, and the note burns away from the bottom where it hangs. (Tickets go on the spike.)
    func finish(_ g: DeadlineGroup) {
        guard !finishing else { return }
        if editing { save(g) }
        if DeskPick.isMine(g) {
            // A new note nobody wrote on just goes away: there's nothing to be done with. (Saving it can have done that.)
            guard let mine = DeskPick.mine(g, engine) else { return }
            guard !TaskNotes.isBlank(mine) else { return engine.deleteManual(id: mine.id) }
        }
        finishing = true
        // (Undo puts it back right here.)
        home = window.window.map { DeskWindows.spot(ofNoteWindow: $0.frame) }
        carrier.stop()
        Sounds.play(.lighter)
        burn = 0.001
        runAfter(NoteFire.catches) {
            Sounds.play(.burn)
            withAnimation(.fire(NoteFire.seconds)) { burn = 1 }
        }
        runAfter(NoteFire.all) { done(g) }
    }

    private func done(_ g: DeadlineGroup) {
        carrier.stop()
        // (With the title it has now: you may have just changed it.)
        let g = TaskFind.latest(g, in: engine.groups + engine.anytime)
        let key = g.taskKey
        // (Its own place, also while it waits on this screen because the other one is unplugged.)
        let place = DeskPlaces.shared.spot("note:" + key) ?? home
        if !completions.isDone(g) { completions.toggle(g, cal: store.calendar, spike: false) }
        if engine.demo { Demo.log("desk note burned") }
        DeskUndo.shared.offer(g.title) { [completions] in
            // Back where it was.
            if let place { DeskPlaces.shared.set("note:" + key, place) }
            completions.undo(key)
        }
    }

    // MARK: Menu

    @ViewBuilder func menu(_ g: DeadlineGroup) -> some View {
        let mine = DeskPick.mine(g, engine)
        let cal = store.calendar
        let now = Date()
        let fmt = Fmt(tz: store.timeZone)
        Button { finish(g) } label: { Label("Done", systemImage: "checkmark") }
        Button { begin(g) } label: { Label(mine != nil ? "Edit" : "Write on it", systemImage: "pencil") }
        Button { completions.toggleFire(g) } label: {
            Label(completions.fired[g.taskKey] == nil ? "Start cooking" : "Stop cooking", systemImage: "frying.pan")
        }
        Menu {
            ForEach(Rail.holdOptions(for: g, cal: cal, now: now), id: \.self) { o in
                Button(o.label + " · " + fmt.string(o.date, "EEE MMM d")) { AppModel.shared.hold(g, until: o.date) }
            }
        } label: { Label("Hold until", systemImage: "pause") }
        if let t = mine {
            Button {
                dueDraft = t.isUndated ? ManualTask.blank(cal: cal).due : g.start
                dueWas = dueDraft
                // (A right-click leaves the keyboard where it was, in Listy's window or another app. Esc and Return are for this now.)
                window.window?.makeKey()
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
        if mine != nil {
            Button(role: .destructive) { AppModel.shared.delete(g) } label: { Label("Delete", systemImage: "trash") }
        } else {
            Button { AppModel.shared.notForMe(g) } label: { Label("Not for me", systemImage: "eye.slash") }
        }
    }

    var duePicker: some View {
        HStack(spacing: Space.s) {
            DuePicker(due: $dueDraft, dayOnly: group.map { $0.allDay && !$0.undated } ?? false)
            IconButton(symbol: "checkmark", name: "Save", prominent: true, size: 28, action: saveDue)
        }
        .padding(Space.m)
        // (The note's window has no light or dark of its own, and would have the Mac's.)
        .preferredColorScheme(store.config.scheme)
    }

    private func saveDue() {
        CardState.move(key, to: dueDraft)
        dueWas = dueDraft
        pickingDue = false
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
    /// Whether the mouse is down on its base. (It goes back to false even if the drag is cut short.)
    @GestureState private var dragging = false

    private func putDown() {
        guard dragStart != nil else { return }
        dragStart = nil
        WindowDrag(window: window, place: "spike", caught: { DeskWindows.caught(spike: $0) }).ended()
        Sounds.play(.stick)
    }

    var body: some View {
        let list = Stations.list(store.config)
        ZStack(alignment: .topLeading) {
            SpikeView(slips: completions.spike, stripe: { Rail.slipStripe($0, engine: engine, list: list) }, onBurned: { completions.burnSpike($0) })
                .overlay(alignment: .topLeading) { SpikeGlint(on: aim.on).position(x: SpikeView.rodX, y: SpikeView.tipY + 2) }
                // It leans up to meet paper held over it.
                .scaleEffect(aim.on ? 1.045 : 1, anchor: UnitPoint(x: SpikeView.rodX / SpikeView.size.width, y: SpikeView.baseY / SpikeView.size.height))
                .animation(.spring(response: 0.28, dampingFraction: 0.58), value: aim.on)
            // A handle over the base for moving the spike (nearly invisible, so it still catches the mouse).
            // (Narrow enough to leave the Burn button beside the base free.)
            Color.black.opacity(0.012)
                .frame(width: 84, height: 34)
                .contentShape(Rectangle())
                .accessibilityElement()
                .instantName("Drag the base to move the spike")
                .position(x: SpikeView.rodX, y: SpikeView.size.height - 20)
                .gesture(
                    DragGesture(minimumDistance: 2, coordinateSpace: .global)
                        .updating($dragging) { _, down, _ in down = true }
                        .onChanged { _ in WindowDrag(window: window, place: "spike").changed(&dragStart) }
                        .onEnded { _ in putDown() }
                )
                .onChange(of: dragging) { _, down in if !down { putDown() } }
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

    static let size = NSSize(width: 250, height: 96)

    /// Just below your pointer, on its screen, and beside the spike rather than on top of it. Near the bottom of the screen it's
    /// above your pointer, never under it: you may be about to tick the next one. From a `list` it comes up next to that, because
    /// the line below may be the next one you tick.
    nonisolated static func place(size: NSSize, mouse: NSPoint, screen: NSRect, spike: NSRect?, list: NSRect? = nil) -> NSPoint {
        if let list {
            let y = min(max(mouse.y - size.height + 30, screen.minY + 6), screen.maxY - size.height - 6)
            let beside = [list.maxX, list.minX - size.width].map { NSRect(origin: NSPoint(x: $0, y: y), size: size) }
            if let free = beside.first(where: { r in screen.contains(r) && !(spike?.intersects(r) ?? false) }) { return free.origin }
        }
        var o = NSPoint(x: mouse.x - size.width / 2, y: mouse.y - size.height - 18)
        if o.y < screen.minY + 6 { o.y = mouse.y + 18 }
        o.x = min(max(o.x, screen.minX + 6), screen.maxX - size.width - 6)
        o.y = min(max(o.y, screen.minY + 6), screen.maxY - size.height - 6)
        if let k = spike?.insetBy(dx: 22, dy: 0), k.intersects(NSRect(origin: o, size: size)) {
            let left = k.minX - size.width
            o.x = left >= screen.minX + 6 ? left : min(k.maxX, screen.maxX - size.width - 6)
        }
        return o
    }

    /// `at`: the box you ticked, when your pointer may have gone on to the next one by now.
    func offer(_ text: String, symbol: String = "checkmark", label: String = "Done", at box: NSPoint? = nil, list: NSRect? = nil,
               undo: @escaping @MainActor () -> Void) {
        close()
        // (Nothing of yours comes up while Listy is locked. The tests have no lock.)
        guard AppModel.shared.gate?.isOpen ?? true else { return }
        action = undo
        let size = Self.size
        let mouse = box ?? NSEvent.mouseLocation
        let screen = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.screens.first)?.visibleFrame ?? DeskWindows.screen
        let spike = DeskWindows.spikeWindow
        let origin = Self.place(size: size, mouse: mouse, screen: screen, spike: spike?.isVisible == true ? spike?.frame : nil, list: list)
        let p = NotePanel(contentRect: NSRect(origin: origin, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        // (Above other windows: you may have ticked something off on a card, or on paper that's in front.)
        p.level = TaskCard.level
        p.title = "Listy: Undo"
        p.contentView = DeskHosting(rootView: UndoSlip(text: text, symbol: symbol, label: label, undo: { [weak self] in
            undo()
            self?.close()
        // (A size of its own: a slip that may choose is one line high, and what doesn't fit on that isn't seen.)
        }).frame(width: size.width, height: size.height, alignment: .top)
            .environment(\.railLook, AppModel.shared.store?.config.lookNow ?? .kitchen))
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

extension String {
    /// Stays on one line, like the date in "Until Mon Jan 4".
    var unbroken: String { replacingOccurrences(of: " ", with: "\u{00A0}") }
}

/// What just happened to a task, torn off a receipt roll, with an arrow to take it back.
struct UndoSlip: View {
    /// A task's name and what there is to say about it. A long name is cut, so the rest can still be read.
    nonisolated static func words(_ title: String, _ more: String?...) -> String {
        let more = more.compactMap { $0 }
        let name = !more.isEmpty && title.count > 32 ? title.prefix(31).trimmingCharacters(in: .whitespaces) + "…" : title
        return ([name] + more).reduce("") { said, next in
            guard let last = said.last else { return next }
            return said + (".!?…".contains(last) ? " " : ". ") + next
        }
    }

    /// What it says when these are done.
    nonisolated static func done(_ all: [DeadlineGroup]) -> String { all.count == 1 ? all[0].title : "\(all.count) tasks" }

    let text: String
    var symbol = "checkmark"
    /// What the symbol means, for VoiceOver.
    var label = "Done"
    let undo: @MainActor () -> Void
    /// It drops into place, a little crooked for a moment, like a slip someone has just put down.
    @State private var down = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.railLook) private var look

    var body: some View {
        let style = look.ticket
        HStack(spacing: 9) {
            // (The next thing you do comes up in the same slip.)
            Symbol(symbol)
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(style.pen)
                .accessibilityLabel(label)
            Text(text)
                .font(style.font(11, weight: .semibold))
                .foregroundStyle(style.print)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: undo) { Image(systemName: "arrow.uturn.backward").font(.system(size: 12, weight: .bold)) }
                .buttonStyle(PrintedButtonStyle(tint: style.print))
                .instantName("Undo")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(TicketPaper(seed: 3))
        .rotationEffect(.degrees(down || reduceMotion ? 0 : -3.5))
        .offset(y: down || reduceMotion ? 0 : -9)
        .opacity(down ? 1 : 0)
        .padding(8)
        .onAppear { withAnimation(reduceMotion ? .easeOut(duration: 0.12) : .spring(response: 0.32, dampingFraction: 0.68)) { down = true } }
        .transition(.opacity)
    }
}

// MARK: - Shared menus and actions

@MainActor
enum DeskActions {
    /// A new task of your own, written right there: on a new sticky note, or with the rail only, on a blank ticket.
    static func newNote(engine: SyncEngine, store: ConfigStore, near: NSWindow?) {
        if store.config.taskNotesOnDesktop && store.config.deskView == .rail {
            NotificationCenter.default.post(name: .listyNewTicket, object: nil)
            return
        }
        if !store.config.taskNotesOnDesktop { store.config.deskChoice = .notes }
        if store.config.notesStyle == .list {
            // (It may not be up yet. Then it looks for this when it is.)
            DeskWindows.writeOnList = true
            NotificationCenter.default.post(name: .listyNewLine, object: nil)
            return
        }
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
    /// A blank ticket on the desktop's rail, to write a new task on.
    static let listyNewTicket = Notification.Name("listyNewTicket")
    /// The desktop's rail had to change how many rails it has (another screen): `rows` in it.
    static let listyRailRows = Notification.Name("listyRailRows")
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
        return st?.marker ?? Color(hex: StationColor.marker(0xFFFFFF))
    }
}
