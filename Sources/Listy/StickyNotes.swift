import SwiftUI
import AppKit
import Combine

// MARK: - What a note is

enum NoteContent: String, Codable, CaseIterable, Identifiable {
    case today, exams, anytime, week, focus, text

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: return "Today & tomorrow"
        case .exams: return "Exams countdown"
        case .anytime: return "No due date"
        case .week: return "This week"
        case .focus: return "Focus timer"
        case .text: return "My note"
        }
    }

    var symbol: String {
        switch self {
        case .today: return "sun.max"
        case .exams: return "graduationcap"
        case .anytime: return "infinity"
        case .week: return "chart.pie"
        case .focus: return "timer"
        case .text: return "pencil"
        }
    }
}

enum NoteFont: String, Codable, CaseIterable, Identifiable {
    case rounded, serif, mono, handwritten, marker, chalk

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rounded: return "Rounded"
        case .serif: return "Serif"
        case .mono: return "Typewriter"
        case .handwritten: return "Handwritten"
        case .marker: return "Marker"
        case .chalk: return "Chalk"
        }
    }

    /// Fonts that come with every Mac, so nothing has to be downloaded.
    func font(_ size: CGFloat, bold: Bool = false) -> Font {
        switch self {
        case .rounded: return .system(size: size, weight: bold ? .bold : .medium, design: .rounded)
        case .serif: return .system(size: size, weight: bold ? .bold : .regular, design: .serif)
        case .mono: return .system(size: size * 0.92, weight: bold ? .bold : .regular, design: .monospaced)
        case .handwritten: return .custom(bold ? "Noteworthy-Bold" : "Noteworthy-Light", size: size * 1.08)
        case .marker: return .custom(bold ? "MarkerFelt-Wide" : "MarkerFelt-Thin", size: size * 1.05)
        case .chalk: return .custom(bold ? "ChalkboardSE-Bold" : "ChalkboardSE-Regular", size: size * 0.95)
        }
    }
}

enum NotePattern: String, Codable, CaseIterable, Identifiable {
    case plain, lines, grid, dots
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// How the paper looks: plain paper, a soft two-color gradient, or frosted glass that shows the desktop through it.
enum NoteFinish: String, Codable, CaseIterable, Identifiable {
    case paper, gradient, glass
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum NoteAlign: String, Codable, CaseIterable, Identifiable {
    case leading, center
    var id: String { rawValue }
    var title: String { self == .leading ? "Left" : "Center" }
    var symbol: String { self == .leading ? "text.alignleft" : "text.aligncenter" }
}

/// Room between lines.
enum NoteSpacing: String, Codable, CaseIterable, Identifiable {
    case compact, regular, airy
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var factor: CGFloat {
        switch self {
        case .compact: return 0.28
        case .regular: return 0.45
        case .airy: return 0.75
        }
    }
}

/// What marks each item in a list.
enum NoteBullet: String, Codable, CaseIterable, Identifiable {
    case dot, circle, dash, blank
    var id: String { rawValue }
    var title: String { self == .blank ? "None" : rawValue.capitalized }
}

enum NotePlacement: String, Codable, CaseIterable, Identifiable {
    /// Behind your windows, like a widget on the desktop.
    case desktop
    /// Floating above other windows.
    case onTop
    var id: String { rawValue }
    var title: String { self == .desktop ? "On the desktop" : "Always on top" }
}

struct NoteStyle: Codable, Hashable {
    var paper: UInt32 = 0xFFF0A3
    var font: NoteFont = .rounded
    var size: Double = 14
    var corner: Double = 6
    var seeThrough: Double = 0
    var tilt: Double = -1.5
    var pattern: NotePattern = .plain
    var tape: Bool = true
    var shadow: Bool = true
    var header: Bool = true
    var placement: NotePlacement = .desktop
    /// Your own text color; nil picks dark or light ink to suit the paper.
    var inkColor: UInt32?
    var align: NoteAlign = .leading
    var spacing: NoteSpacing = .regular
    /// The most items a list note shows (it shows fewer if they don't fit).
    var maxItems: Int = 6
    /// Course and time under each item.
    var details: Bool = true
    var bullet: NoteBullet = .dot
    var finish: NoteFinish = .paper
    /// The second color of a gradient; nil uses a deeper shade of the paper.
    var paper2: UInt32?
    /// A hairline edge around the note.
    var border: Bool = false
    /// An emoji or a couple of letters in the corner.
    var sticker: String = ""

    init() {}

    init(paper: UInt32, font: NoteFont = .rounded, tilt: Double = -1.5, pattern: NotePattern = .plain, tape: Bool = true) {
        self.paper = paper
        self.font = font
        self.tilt = tilt
        self.pattern = pattern
        self.tape = tape
    }

    // Missing values fall back to the defaults, so notes saved by older versions still load.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = NoteStyle()
        paper = (try? c.decodeIfPresent(UInt32.self, forKey: .paper)) ?? d.paper
        font = (try? c.decodeIfPresent(NoteFont.self, forKey: .font)) ?? d.font
        size = (try? c.decodeIfPresent(Double.self, forKey: .size)) ?? d.size
        corner = (try? c.decodeIfPresent(Double.self, forKey: .corner)) ?? d.corner
        seeThrough = (try? c.decodeIfPresent(Double.self, forKey: .seeThrough)) ?? d.seeThrough
        tilt = (try? c.decodeIfPresent(Double.self, forKey: .tilt)) ?? d.tilt
        pattern = (try? c.decodeIfPresent(NotePattern.self, forKey: .pattern)) ?? d.pattern
        tape = (try? c.decodeIfPresent(Bool.self, forKey: .tape)) ?? d.tape
        shadow = (try? c.decodeIfPresent(Bool.self, forKey: .shadow)) ?? d.shadow
        header = (try? c.decodeIfPresent(Bool.self, forKey: .header)) ?? d.header
        placement = (try? c.decodeIfPresent(NotePlacement.self, forKey: .placement)) ?? d.placement
        inkColor = try? c.decodeIfPresent(UInt32.self, forKey: .inkColor)
        align = (try? c.decodeIfPresent(NoteAlign.self, forKey: .align)) ?? d.align
        spacing = (try? c.decodeIfPresent(NoteSpacing.self, forKey: .spacing)) ?? d.spacing
        maxItems = min(8, max(1, (try? c.decodeIfPresent(Int.self, forKey: .maxItems)) ?? d.maxItems))
        details = (try? c.decodeIfPresent(Bool.self, forKey: .details)) ?? d.details
        bullet = (try? c.decodeIfPresent(NoteBullet.self, forKey: .bullet)) ?? d.bullet
        finish = (try? c.decodeIfPresent(NoteFinish.self, forKey: .finish)) ?? d.finish
        paper2 = try? c.decodeIfPresent(UInt32.self, forKey: .paper2)
        border = (try? c.decodeIfPresent(Bool.self, forKey: .border)) ?? d.border
        sticker = String(((try? c.decodeIfPresent(String.self, forKey: .sticker)) ?? d.sticker).prefix(4))
    }

    /// The text color: yours, or dark ink on light paper and white on dark paper.
    var ink: Color {
        if let inkColor { return Color(hex: inkColor) }
        return StationColor.isDark(paper) ? .white : Color(hex: 0x2A2722)
    }

    /// The gradient's second color: yours, or the paper's color turned a little warmer and deeper.
    var gradientEnd: UInt32 {
        if let paper2 { return paper2 }
        let (h, sat, l) = StationColor.hsl(paper)
        return StationColor.fromHSL((h + 24).truncatingRemainder(dividingBy: 360), min(1, sat * 1.05), max(0.08, l - 0.07))
    }

    /// Paper colors offered first: soft pastels, two darks, and the DLSU and UP colors.
    /// Any other color can be picked with the custom color button.
    static let papers: [UInt32] = [0xFFF1B8, 0xF9DCE1, 0xDCE8F7, 0xDCEFD9, 0xE7E1F7, 0xFBE1CC,
                                   0xFAF8F3, 0xD5EEE6, 0x2C3038, 0x1F3A2E, 0x00703C, 0x7B1113]
    /// Text colors offered for "your own" ink.
    static let inks: [UInt32] = [0x2A2722, 0x5B5346, 0x1F3A5F, 0x00703C, 0x7B1113, 0xFFFFFF]
}

struct NoteFrame: Codable, Hashable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    var rect: NSRect { NSRect(x: x, y: y, width: width, height: height) }

    init(_ r: NSRect) {
        x = r.origin.x
        y = r.origin.y
        width = r.size.width
        height = r.size.height
    }
}

struct StickyNote: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var content: NoteContent
    var text: String = ""
    var style = NoteStyle()
    var onDesktop: Bool = true
    var frame: NoteFrame?

    init(content: NoteContent, style: NoteStyle = NoteStyle(), onDesktop: Bool = true, text: String = "") {
        self.content = content
        self.style = style
        self.onDesktop = onDesktop
        self.text = text
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        // (A kind this version doesn't have: what's written on it is what counts.)
        content = (try? c.decodeIfPresent(NoteContent.self, forKey: .content)) ?? .text
        text = (try? c.decodeIfPresent(String.self, forKey: .text)) ?? ""
        style = (try? c.decodeIfPresent(NoteStyle.self, forKey: .style)) ?? NoteStyle()
        onDesktop = (try? c.decodeIfPresent(Bool.self, forKey: .onDesktop)) ?? true
        frame = try? c.decodeIfPresent(NoteFrame.self, forKey: .frame)
    }

    /// The notes you start with, ready in the gallery. (None is on the desktop: your tasks are there already.)
    static var starters: [StickyNote] {
        [
            StickyNote(content: .exams, style: NoteStyle(paper: 0xF9DCE1, font: .rounded, tilt: 1.2, pattern: .plain), onDesktop: false),
            StickyNote(content: .text, style: NoteStyle(paper: 0xDCE8F7, font: .marker, tilt: -0.8, pattern: .grid),
                       onDesktop: false, text: "Drink water ☺︎\nOne ticket at a time.")
        ]
    }

    /// The last of those used to come without tape, which looked like a mistake. One that still looks the way it came
    /// gets its tape; a note you've restyled is left alone.
    static func taped(_ notes: [StickyNote]) -> [StickyNote] {
        let old = NoteStyle(paper: 0xDCE8F7, font: .marker, tilt: -0.8, pattern: .grid, tape: false)
        return notes.map { note in
            guard note.content == .text, note.style == old else { return note }
            var note = note
            note.style.tape = true
            return note
        }
    }

    /// Notes changed on another Mac too (iCloud Drive): what was changed here since `base`, put on top of theirs.
    static func merged(base: [StickyNote], mine: [StickyNote], theirs: [StickyNote]) -> [StickyNote] {
        let before = Dictionary(base.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let here = Dictionary(mine.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var all: [StickyNote] = []
        for note in theirs {
            if let own = here[note.id] {
                guard let old = before[note.id] else {
                    all.append(own)
                    continue
                }
                // (Part by part: moving a note here never takes back the words written on it there.)
                var both = note
                if own.content != old.content { both.content = own.content }
                if own.text != old.text { both.text = own.text }
                if own.style != old.style { both.style = own.style }
                if own.onDesktop != old.onDesktop { both.onDesktop = own.onDesktop }
                if own.frame != old.frame { both.frame = own.frame }
                all.append(both)
            } else if before[note.id] == nil || note.text != before[note.id]?.text {
                // (New there, or thrown away here while words were written on it there. Those aren't lost.)
                all.append(note)
            }
        }
        let there = Set(theirs.map { $0.id })
        all += mine.filter { !there.contains($0.id) && $0 != before[$0.id] }
        return all
    }
}

/// Your notes as they're read from the file. Earlier versions had one more kind, "Up next": a list of what your tasks' own notes
/// or the rail show already. It's left out every time, however it was made to look and whichever Mac or version saved it, so
/// nothing can bring it back. (If something was written on it, as "My note", it stays as that, off the desktop.)
struct SavedNotes: Decodable {
    static let gone = "upNext"
    let notes: [StickyNote]
    /// Whether the file still has one, so it's written again without it.
    let hadOld: Bool

    private struct Kind: Decodable { let content: String? }

    init(from decoder: Decoder) throws {
        let list = try decoder.singleValueContainer()
        let kinds = try list.decode([Kind].self)
        hadOld = kinds.contains { $0.content == Self.gone }
        notes = try zip(list.decode([StickyNote].self), kinds).compactMap { note, kind in
            guard kind.content == Self.gone else { return note }
            guard !note.text.isEmpty else { return nil }
            var note = note
            note.onDesktop = false
            return note
        }
    }
}

// MARK: - Keeping notes

@MainActor
final class NotesStore: ObservableObject {
    @Published var notes: [StickyNote] {
        didSet { scheduleSave() }
    }
    @Published var selected: String?
    private var saveTask: Task<Void, Never>?
    /// The notes as they were when they were last read or saved here.
    private var base: [StickyNote]
    /// Yours are there but couldn't be read (still coming from iCloud Drive, say): these are only shown meanwhile.
    private var standIns = false
    private static let file = "notes.json"

    init() {
        let file = Storage.load(SavedNotes.self, from: NotesStore.file), saved = file?.notes
        let first = saved ?? StickyNote.starters
        base = first
        notes = first
        standIns = saved == nil && NotesStore.isThere
        selected = notes.first?.id
        // (Yours come first: what's changed on them waits until they can be read.)
        guard !standIns else { return }
        let changed = NotesStore.brought(first, defaults: Demo.isOn ? Demo.defaults : .standard)
        if let file, file.hadOld || changed != file.notes {
            notes = changed
            base = changed
            Storage.save(changed, to: NotesStore.file)
        }
    }

    /// Notes from earlier versions, brought up to date. It's done once, so tape you take off afterwards stays off.
    static func brought(_ saved: [StickyNote], defaults: UserDefaults) -> [StickyNote] {
        guard !defaults.bool(forKey: "starterNoteTaped") else { return saved }
        defaults.set(true, forKey: "starterNoteTaped")
        return StickyNote.taped(saved)
    }

    /// Your notes as they're saved, or nil when there are none or they can't be read.
    private static func read() -> [StickyNote]? { Storage.load(SavedNotes.self, from: file)?.notes }

    /// What the notes on the desktop are called ("This week, Focus timer"), or nil when there are none.
    var deskNames: String? {
        let names = notes.filter(\.onDesktop).map(\.content.title)
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }

    func reload() {
        let saved = NotesStore.read()
        notes = saved ?? notes
        base = notes
        standIns = saved == nil && NotesStore.isThere
    }

    private static var isThere: Bool { FileManager.default.fileExists(atPath: Storage.url(file).path) }

    /// Nothing's changed but where they are, which happens by itself.
    private var isUntouched: Bool {
        func placeless(_ all: [StickyNote]) -> [StickyNote] { all.map { n in var n = n; n.frame = nil; return n } }
        return placeless(notes) == placeless(base)
    }

    func binding(_ id: String) -> Binding<StickyNote>? {
        guard let note = notes.first(where: { $0.id == id }) else { return nil }
        return Binding(
            get: { self.notes.first { $0.id == id } ?? note },
            set: { new in
                if let i = self.notes.firstIndex(where: { $0.id == id }) { self.notes[i] = new }
            }
        )
    }

    @discardableResult
    func add(_ content: NoteContent) -> StickyNote {
        let paper = NoteStyle.papers[notes.count % 8]
        var n = StickyNote(content: content, style: NoteStyle(paper: paper, tilt: Double((notes.count % 3) - 1) * 1.2))
        if content == .text { n.text = "Write anything here." }
        notes.append(n)
        selected = n.id
        Sounds.play(.note)
        return n
    }

    func duplicate(_ id: String) {
        guard var n = notes.first(where: { $0.id == id }) else { return }
        n.id = UUID().uuidString
        if let f = n.frame { n.frame = NoteFrame(f.rect.offsetBy(dx: 24, dy: -24)) }
        notes.append(n)
        selected = n.id
    }

    func remove(_ id: String) {
        notes.removeAll { $0.id == id }
        if selected == id { selected = notes.first?.id }
    }

    func setFrame(_ id: String, _ r: NSRect) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        let f = NoteFrame(r)
        if notes[i].frame != f { notes[i].frame = f }
    }

    /// The note's size on the desktop, keeping its top-left corner where it is.
    func setSize(_ id: String, _ size: NSSize) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        let old = notes[i].frame?.rect ?? NoteWindows.defaultRect(index: i)
        notes[i].frame = NoteFrame(NSRect(x: old.minX, y: old.maxY - size.height, width: size.width, height: size.height))
    }

    struct SizePreset: Hashable {
        let name: String
        let width: CGFloat
        let height: CGFloat
        var size: NSSize { NSSize(width: width, height: height) }
    }

    static let sizes: [SizePreset] = [SizePreset(name: "S", width: 210, height: 180),
                                      SizePreset(name: "M", width: 260, height: 230),
                                      SizePreset(name: "L", width: 320, height: 300)]

    func update(_ id: String, _ change: (inout StickyNote) -> Void) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        change(&notes[i])
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard let self, !Task.isCancelled else { return }
            self.save()
        }
    }

    /// Changed on another Mac (iCloud Drive), and nothing here is waiting to be saved: show it as it is there.
    func catchUp() {
        guard notes == base || (standIns && isUntouched), Storage.changedElsewhere(NotesStore.file) else { return }
        reload()
    }

    /// Writes down what changed. (Also as Listy quits, so the last words you typed are in it.)
    func save() {
        guard notes != base else { return }
        // (They're never saved in the place of yours, unless you write on them.)
        if standIns, isUntouched { return }
        standIns = false
        if Storage.changedElsewhere(NotesStore.file), let theirs = NotesStore.read() {
            let both = StickyNote.merged(base: base, mine: notes, theirs: theirs)
            if both != notes { notes = both }
        }
        if Storage.save(notes, to: NotesStore.file) { base = notes }
    }
}

// MARK: - Notes on the desktop

/// A note window that can take typing (for "My note") without bringing the whole app forward.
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

    override var level: NSWindow.Level {
        get { super.level }
        set {
            // (While Peek is up, "on the desktop" and "in front of everything" are the same level.)
            own = newValue == Peek.front ? NoteWindows.behind : newValue
            super.level = lifted ? Peek.front : own
        }
    }

    /// Peek went up or down: to the front of everything, or back where it belongs.
    func follow() {
        super.level = lifted ? Peek.front : own
        // (Over a full-screen app too, and beside whatever Stage Manager has out.)
        if Peek.shared.up {
            collectionBehavior.insert(.canJoinAllApplications)
        } else {
            collectionBehavior.remove(.canJoinAllApplications)
        }
        if isVisible { self.orderFrontRegardless() }
    }

    /// Esc puts everything back, once you've finished writing.
    override func sendEvent(_ event: NSEvent) {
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

/// Shows each note marked "on the desktop" in its own borderless window, behind your other windows
/// (or above them, if you choose). Positions are remembered.
@MainActor
final class NoteWindows {
    /// Extra room around a note's saved frame, for its tape and for it to bend and swing in. The saved frames stay as
    /// they were.
    static let room: CGFloat = 84

    static func windowFrame(for note: NSRect) -> NSRect { note.insetBy(dx: -room, dy: -room) }
    static func noteFrame(for window: NSRect) -> NSRect { window.insetBy(dx: room, dy: room) }

    private var panels: [String: NotePanel] = [:]
    private var placements: [String: NotePlacement] = [:]
    private var away = PaperAway()
    private var watch: AnyCancellable?
    private var screens: AnyCancellable?
    private let notes: NotesStore
    private let store: ConfigStore
    private let wrap: (AnyView) -> AnyView

    /// `wrap` adds the app's shared data to each note's view.
    init(notes: NotesStore, store: ConfigStore, wrap: @escaping (AnyView) -> AnyView) {
        self.notes = notes
        self.store = store
        self.wrap = wrap
    }

    func start() {
        watch = notes.$notes
            .combineLatest(store.$config.map(\.notesOnDesktop).removeDuplicates())
            .receive(on: RunLoop.main)
            .sink { [weak self] list, enabled in self?.sync(list, enabled: enabled) }
        // A screen unplugged or resized: bring any note left off every screen where it can be seen. Its screen is back: so is it.
        screens = NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .debounce(for: .milliseconds(300), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.rescue() }
    }

    /// Puts every note away (someone signed out).
    func stop() {
        watch = nil
        screens = nil
        for (_, p) in panels { p.discard() }
        panels = [:]
        placements = [:]
        away = PaperAway()
    }

    /// Whether enough of a note is on one of the screens to see and grab it.
    static func inReach(_ note: NSRect) -> Bool { visible(windowFrame(for: note)) }

    /// Whether enough of a window's rectangle is on one of the screens.
    static func visible(_ rect: NSRect) -> Bool {
        NSScreen.screens.contains { $0.visibleFrame.intersects(rect.insetBy(dx: rect.width * 0.3, dy: rect.height * 0.3)) }
    }

    private func rescue() {
        for (i, entry) in panels.sorted(by: { $0.key < $1.key }).enumerated() {
            let p = entry.value, now = Self.noteFrame(for: p.frame)
            let own = notes.notes.first { $0.id == entry.key }?.frame?.rect
            let to: NSRect
            switch away.step(entry.key, home: own.map { Self.inReach($0) }, seen: Self.inReach(now)) {
            case .stay: continue
            case .borrow: to = NSRect(origin: startRect(index: i).origin, size: now.size)
            case .home: to = own ?? now
            }
            p.setFrame(Self.windowFrame(for: to), display: true)
        }
    }

    /// Where paper on the desktop sits: above the desktop icons, below every app's windows. While Peek is up it's in front
    /// of them all, and so is a note made meanwhile.
    static var desktopLevel: NSWindow.Level { Peek.shared.up ? Peek.front : behind }

    /// `--desk-level N` (N layers above the icons) is for trying other levels while testing.
    static let behind: NSWindow.Level = {
        let icons = Int(CGWindowLevelForKey(.desktopIconWindow))
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--desk-level"), i + 1 < args.count, let n = Int(args[i + 1]) {
            return NSWindow.Level(rawValue: icons + n)
        }
        return NSWindow.Level(rawValue: icons + 1)
    }()

    private func sync(_ list: [StickyNote], enabled: Bool) {
        let wanted = enabled ? list.filter(\.onDesktop) : []
        let ids = Set(wanted.map(\.id))
        for (id, panel) in panels where !ids.contains(id) {
            panel.discard()
            panels[id] = nil
            placements[id] = nil
        }
        for (i, note) in wanted.enumerated() {
            if let panel = panels[note.id] {
                if placements[note.id] != note.style.placement {
                    panel.level = note.style.placement == .desktop ? Self.desktopLevel : .floating
                    placements[note.id] = note.style.placement
                }
                if let f = note.frame, !Self.resizing.contains(note.id), Self.noteFrame(for: panel.frame).size != f.rect.size {
                    let r = Self.place(f.rect, now: Self.noteFrame(for: panel.frame), seen: Self.inReach(f.rect))
                    panel.setFrame(Self.windowFrame(for: r), display: true)
                }
            } else {
                open(note, index: i)
            }
        }
    }

    /// Where a note goes when its size changes: to its own place, or when that's on a screen that isn't there now, it stays
    /// where it is, by its top-left corner.
    static func place(_ saved: NSRect, now: NSRect, seen: Bool) -> NSRect {
        seen ? saved : NSRect(x: now.minX, y: now.maxY - saved.height, width: saved.width, height: saved.height)
    }

    /// Where a new note goes: down the right side of the main screen, then the next column to the left
    /// (never off the bottom of the screen).
    static func defaultRect(index: Int) -> NSRect {
        defaultRect(index: index, screen: (NSScreen.screens.first ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900))
    }

    /// Columns from the top right, as many as fit on the screen; when they run out, the next notes pile on a little
    /// lower and to the left, so no two notes ever start in the same place (even on a small screen).
    static func defaultRect(index: Int, screen: NSRect) -> NSRect {
        let size = NSSize(width: 260, height: 230)
        let rows = max(1, Int((screen.height - 40) / 250))
        let columns = max(1, Int((screen.width - 50) / (size.width + 24)))
        let capacity = rows * columns
        let pile = CGFloat(index / capacity), slot = index % capacity
        let col = CGFloat(slot / rows), row = CGFloat(slot % rows)
        let x = screen.maxX - size.width - 40 - col * (size.width + 24) - pile * 24
        let y = screen.maxY - size.height - 40 - row * 250 - pile * 20
        return NSRect(x: max(screen.minX + 10, x), y: max(screen.minY + 10, y), width: size.width, height: size.height)
    }

    /// Notes whose corner is being dragged right now.
    static var resizing: Set<String> = []
    /// The smallest a note can be.
    static let smallest = NSSize(width: 170, height: 140)

    /// The first free place for a note with none of its own, clear of your Mac's widgets and of the paper that's up.
    private func startRect(index: Int) -> NSRect {
        let widgets = DeskWidgets.frames(), taken = NotePanel.taken()
        for i in index..<(index + 40) {
            let r = Self.defaultRect(index: i), paper = r.insetBy(dx: NoteCard.edge, dy: NoteCard.edge)
            if !DeskWidgets.covered(paper, by: widgets) && !NotePanel.covers(paper, taken) { return r }
        }
        return Self.defaultRect(index: index)
    }

    private func open(_ note: StickyNote, index: Int) {
        let saved = note.frame?.rect, home = saved.flatMap { Self.inReach($0) ? $0 : nil }
        away.opens(note.id, home: saved == nil ? nil : home != nil)
        let rect = home ?? startRect(index: index)
        let p = NotePanel(contentRect: Self.windowFrame(for: rect), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        p.level = note.style.placement == .desktop ? Self.desktopLevel : .floating
        p.title = "Sticky note: \(note.content.title)"
        let around = Self.room + NoteCard.edge
        p.room = NSEdgeInsets(top: around, left: around, bottom: around, right: around)
        let ref = WindowRef()
        ref.window = p
        p.handle = ref
        p.contentView = DeskHosting(rootView: wrap(AnyView(DesktopNote(id: note.id, window: ref))))
        p.orderFrontRegardless()
        panels[note.id] = p
        placements[note.id] = note.style.placement
        // Its first place is kept, so changing its size later never moves it.
        if note.frame == nil {
            let id = note.id
            runAfter(0) { [notes] in notes.setFrame(id, rect) }
        }
    }
}

// MARK: - Drawing a note

/// The outline of a designed note: a square with rounded corners that can bend. `origin` is where its top-left corner is
/// on the sheet that bends (there's room around it for its shadow).
struct NoteOutline: Shape {
    let corner: CGFloat
    var bend: PaperBend? = nil
    var origin: CGPoint = .zero

    func path(in r: CGRect) -> Path {
        guard let bend, !bend.isFlat else { return RoundedRectangle(cornerRadius: corner, style: .continuous).path(in: r) }
        let q = min(corner, min(r.width, r.height) / 2)
        // Around the note from the top left, with points close enough together to curve.
        var points: [CGPoint] = []
        func side(_ a: CGPoint, _ b: CGPoint) {
            for i in 0...8 { points.append(CGPoint(x: a.x + (b.x - a.x) * CGFloat(i) / 8, y: a.y + (b.y - a.y) * CGFloat(i) / 8)) }
        }
        func round(_ x: CGFloat, _ y: CGFloat, from start: Double) {
            guard q > 0.5 else { return }
            for i in 1..<6 {
                let t = (start + 90 * Double(i) / 6) * .pi / 180
                points.append(CGPoint(x: x + q * CGFloat(cos(t)), y: y + q * CGFloat(sin(t))))
            }
        }
        let w = r.width, h = r.height
        side(CGPoint(x: q, y: 0), CGPoint(x: w - q, y: 0))
        round(w - q, q, from: -90)
        side(CGPoint(x: w, y: q), CGPoint(x: w, y: h - q))
        round(w - q, h - q, from: 0)
        side(CGPoint(x: w - q, y: h), CGPoint(x: q, y: h))
        round(q, h - q, from: 90)
        side(CGPoint(x: 0, y: h - q), CGPoint(x: 0, y: q))
        round(q, q, from: 180)
        var path = Path()
        path.addLines(points.map { p in
            let to = bend.point(x: p.x + origin.x, y: p.y + origin.y)
            return CGPoint(x: r.minX + to.x - origin.x, y: r.minY + to.y - origin.y)
        })
        path.closeSubpath()
        return path
    }
}

/// The paper of a designed note: its color, a pattern, and a cut edge. It bends in your hand; frosted glass
/// doesn't.
struct NotePaper: View {
    let style: NoteStyle
    /// On the desktop, frosted glass blurs the desktop behind the note.
    var live = false
    /// Where the paper's corner is on the sheet that bends.
    var origin: CGPoint = .zero
    @Environment(\.sheetBend) private var bend
    @Environment(\.sheetScrunched) private var scrunched

    var body: some View {
        let shape = NoteOutline(corner: style.corner, bend: bend, origin: origin)
        let solid: Double = 1 - style.seeThrough * 0.85
        ZStack(alignment: .top) {
            switch style.finish {
            case .paper:
                shape.fill(Color(hex: style.paper).opacity(solid))
            case .gradient:
                shape.fill(LinearGradient(colors: [Color(hex: style.paper), Color(hex: style.gradientEnd)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing).opacity(solid))
            case .glass:
                Group {
                    if live {
                        BehindWindowBlur()
                    } else {
                        Rectangle().fill(.regularMaterial)
                    }
                }
                .clipShape(shape)
                shape.fill(Color(hex: style.paper).opacity(0.42 * (1 - style.seeThrough * 0.8)))
            }
            if style.finish != .glass {
                // Light from the top left.
                shape.fill(LinearGradient(stops: [
                    .init(color: Color.white.opacity(0.18 * solid), location: 0),
                    .init(color: Color.white.opacity(0), location: 0.45),
                    .init(color: Color.black.opacity(0.02 * solid), location: 1)
                ], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            switch style.pattern {
            case .plain:
                EmptyView()
            case .lines:
                PaperPattern(pattern: .lines, bend: bend, origin: origin).stroke(style.ink.opacity(0.1), lineWidth: 1).mask { shape }
            case .grid:
                PaperPattern(pattern: .grid, bend: bend, origin: origin).stroke(style.ink.opacity(0.09), lineWidth: 1).mask { shape }
            case .dots:
                PaperPattern(pattern: .dots, bend: bend, origin: origin).fill(style.ink.opacity(0.18)).mask { shape }
            }
            if style.border {
                shape.stroke(style.ink.opacity(0.18), lineWidth: 1)
            } else {
                CutEdge(shape: shape, strength: style.finish == .glass ? 0.9 : 0.8 * solid)
            }
        }
        .compositingGroup()
        .opacity(scrunched ? 0 : 1)
    }
}

/// The blur behind a frosted-glass note: whatever is behind the note's window (your desktop picture).
struct BehindWindowBlur: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// Ruled lines, a grid or dots, drawn as a plain shape (no Canvas), so it renders the same on every Mac,
/// including Intel Macs and virtual machines without full graphics support.
struct PaperPattern: Shape {
    let pattern: NotePattern
    /// How the paper it's printed on is bent, and where that paper's corner is on the sheet.
    var bend: PaperBend? = nil
    var origin: CGPoint = .zero

    func path(in r: CGRect) -> Path {
        let flat = printed(in: r)
        guard let bend, !bend.isFlat else { return flat }
        func moved(_ p: CGPoint) -> CGPoint {
            let to = bend.point(x: p.x + origin.x, y: p.y + origin.y)
            return CGPoint(x: to.x - origin.x, y: to.y - origin.y)
        }
        var out = Path()
        var last = CGPoint.zero
        flat.forEach { piece in
            switch piece {
            case .move(let to):
                out.move(to: moved(to))
                last = to
            case .line(let to):
                // A long line needs points along it, or it couldn't curve.
                for i in 1...8 { out.addLine(to: moved(CGPoint(x: last.x + (to.x - last.x) * CGFloat(i) / 8, y: last.y + (to.y - last.y) * CGFloat(i) / 8))) }
                last = to
            case .quadCurve(let to, let c):
                out.addQuadCurve(to: moved(to), control: moved(c))
                last = to
            case .curve(let to, let a, let b):
                out.addCurve(to: moved(to), control1: moved(a), control2: moved(b))
                last = to
            case .closeSubpath:
                out.closeSubpath()
            }
        }
        return out
    }

    private func printed(in r: CGRect) -> Path {
        var p = Path()
        let step: CGFloat = 22
        // A note is never this big; the cap keeps a bad size from drawing forever.
        let w = min(max(r.width, 0), 4000), h = min(max(r.height, 0), 4000)
        guard w.isFinite, h.isFinite, w > 0, h > 0 else { return p }
        switch pattern {
        case .plain:
            break
        case .lines:
            var y: CGFloat = 40
            while y < h { p.move(to: CGPoint(x: 12, y: y)); p.addLine(to: CGPoint(x: w - 12, y: y)); y += step }
        case .grid:
            var x: CGFloat = step / 2
            while x < w { p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: h)); x += step }
            var y: CGFloat = step / 2
            while y < h { p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: w, y: y)); y += step }
        case .dots:
            var y: CGFloat = step / 2
            while y < h {
                var x: CGFloat = step / 2
                while x < w { p.addEllipse(in: CGRect(x: x - 1.2, y: y - 1.2, width: 2.4, height: 2.4)); x += step }
                y += step
            }
        }
        return p
    }
}

/// A note on the desktop: the shared drawing plus right-click options.
struct DesktopNote: View {
    let id: String
    /// Its window, to move it with the note.
    var window: WindowRef? = nil
    @EnvironmentObject var notes: NotesStore
    @EnvironmentObject var store: ConfigStore
    @State private var lifted = false
    /// Done with: it burns away (0 whole, 1 gone).
    @State private var burn: CGFloat = 0
    /// Taken off with its cross: it fades.
    @State private var leaving = false
    @State private var hovering = false
    /// Whether its tape is off the wall (it stays on the note).
    @State private var peel: CGFloat = 0
    /// Carries the note: it bends and swings from where you hold it.
    @State private var carrier = PaperCarrier(paper: CGSize(width: 260, height: 230), room: CGSize(width: NoteWindows.room, height: NoteWindows.room),
                                              lean: PaperSwing.noteLean - 2, curl: PaperSwing.noteCurl - 2)
    /// Whether the mouse is down on it. (It goes back to false even if the drag is cut short.)
    @GestureState private var dragging = false
    /// Dragging the corner to resize it.
    @State private var resizeStart: (mouse: NSPoint, frame: NSRect)?
    @GestureState private var resizing = false

    var body: some View {
        if let note = notes.notes.first(where: { $0.id == id }) {
            NoteCard(note: note, live: true, peel: peel, carrier: carrier)
                .overlay(alignment: .bottomTrailing) {
                    if note.content == .text {
                        // Done with a note of your own: it burns off the desktop (it stays in Listy's Sticky Notes).
                        HandCheckButton(ink: note.style.ink, tickInk: Ink.red, size: 19,
                                        help: "Done with this note (it stays in Listy's Sticky Notes)", action: { finishText() })
                            .ridesOnSheet()
                            .padding(.trailing, 30)
                            .padding(.bottom, 16)
                    }
                }
                .overlay(alignment: .bottomTrailing) { resizeCorner(note) }
                .overlay(alignment: .topLeading) { cross }
                // Lifted off the desktop while you hold it: a little bigger, a deeper shadow, and it swings.
                .shadow(color: .black.opacity(lifted ? 0.3 : 0), radius: lifted ? 10 : 0, x: 2, y: lifted ? 8 : 0)
                .modifier(HeldNote(carrier: carrier, scale: lifted ? 1.03 : 1, bends: note.style.finish != .glass))
                .rotationEffect(.degrees(note.style.tilt))
                .modifier(BurnAway(progress: burn, seed: PaperTone.seed(note.id), slant: 0.2))
                .opacity(leaving ? 0 : 1)
                .contentShape(Rectangle())
                .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
                // Press and drag anywhere on the note to move it. A click opens it in Listy to change it
                // (a "My note" note you just click and type in).
                .gesture(move.exclusively(before: TapGesture().onEnded {
                    if note.content != .text { AppModel.shared.showNote(id) }
                }))
                .onChange(of: dragging) { _, down in if !down { putDown() } }
                .contextMenu {
                    Button { AppModel.shared.showNote(id) } label: { Label("Change its look", systemImage: "paintpalette") }
                    Toggle("Keep on top of windows", isOn: Binding(
                        get: { note.style.placement != .desktop },
                        set: { on in notes.update(id) { $0.style.placement = on ? .onTop : .desktop } }
                    ))
                    Button { takeOff() } label: { Label(Self.takeOffName, systemImage: "xmark") }
                    Divider()
                    DeskSettingsMenu()
                }
                .accessibilityAction(named: Self.takeOffName) { takeOff() }
                // (Listy is closing: what burns is done.)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    guard burn > 0 else { return }
                    burnt()
                    notes.save()
                }
                .onReceive(NotificationCenter.default.publisher(for: .listyDemoCarryDesigned)) { _ in
                    if Demo.isOn, notes.notes.first(where: \.onDesktop)?.id == id { demoCarry() }
                }
                .padding(NoteWindows.room)
        }
    }

    /// The note comes away with its tape when you start dragging, follows your pointer exactly and swings from it, and it's
    /// taped up again where you let go.
    var move: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .updating($dragging) { _, down, _ in down = true }
            .onChanged { _ in
                if !carrier.held { pickUp() }
                carrier.follow()
            }
            .onEnded { _ in putDown() }
    }

    func pickUp() {
        guard let w = window?.window, burn == 0 else { return }
        Demo.log("drag sticky note")
        w.orderFrontRegardless()
        carrier.fit(paper: NoteWindows.noteFrame(for: w.frame).size, room: CGSize(width: NoteWindows.room, height: NoteWindows.room))
        // (The paper is 14 points inside that frame, which leaves the rest for its shadow.)
        carrier.keep = 6
        carrier.tilt = notes.notes.first { $0.id == id }?.style.tilt ?? 0
        let way = store.config.tapeWay
        carrier.grab(window: w, jolt: way.jolt, clings: way.peels) {
            Sounds.play(.peel)
            peel = TapeSpot.held
        }
        withAnimation(.spring(response: 0.24, dampingFraction: 0.72)) { lifted = true }
    }

    func putDown() {
        guard carrier.held else { return }
        let cameOff = peel > 0.01
        carrier.letGo(hang: CGPoint(x: carrier.paper.width / 2, y: 16))
        Demo.log("dropped sticky note")
        if let w = window?.window { notes.setFrame(id, NoteWindows.noteFrame(for: w.frame)) }
        withAnimation(.spring(response: 0.26, dampingFraction: 0.7)) { lifted = false }
        withAnimation(.easeInOut(duration: 0.16)) { peel = 0 }
        if cameOff { runAfter(0.13) { if !carrier.held { Sounds.play(.stick) } } }
    }

    /// Carries it around with a pretend hand, to look at it closely (sample data only).
    func demoCarry() {
        guard let w = window?.window else { return }
        let hand = DemoHand(start: NSPoint(x: w.frame.midX - 60, y: w.frame.midY + 70), mirrored: true)
        carrier.pointer = { hand.now }
        pickUp()
        runAfter(DemoHand.seconds) { putDown() }
        runAfter(DemoHand.seconds + 0.5) { carrier.pointer = { NSEvent.mouseLocation } }
    }

    /// The corner you drag to make the note bigger or smaller. It's clearer while the pointer is on the note.
    func resizeCorner(_ note: StickyNote) -> some View {
        ResizeCorner()
            .stroke(note.style.ink.opacity(0.45), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
            .frame(width: 9, height: 9)
            .frame(width: 24, height: 24)
            .ridesOnSheet()
            .contentShape(Rectangle())
            .instantName("Drag to resize the note")
            .padding(14)
            .opacity(lifted ? 0 : (hovering ? 1 : 0.35))
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .updating($resizing) { _, down, _ in down = true }
                    .onChanged { _ in resize() }
                    .onEnded { _ in resized() }
            )
            .onChange(of: resizing) { _, down in if !down { resized() } }
            .accessibilityHidden(true)
    }

    private func resized() {
        guard resizeStart != nil else { return }
        resizeStart = nil
        NoteWindows.resizing.remove(id)
        if let w = window?.window { notes.setFrame(id, NoteWindows.noteFrame(for: w.frame)) }
    }

    private func resize() {
        guard let w = window?.window else { return }
        let mouse = NSEvent.mouseLocation
        if resizeStart == nil {
            resizeStart = (mouse, NoteWindows.noteFrame(for: w.frame))
            NoteWindows.resizing.insert(id)
        }
        guard let s = resizeStart else { return }
        // The top-left corner stays put; the corner you hold follows the pointer.
        let width = min(900, max(NoteWindows.smallest.width, s.frame.width + mouse.x - s.mouse.x))
        let height = min(900, max(NoteWindows.smallest.height, s.frame.height - mouse.y + s.mouse.y))
        w.setFrame(NoteWindows.windowFrame(for: NSRect(x: s.frame.minX, y: s.frame.maxY - height, width: width, height: height)), display: true)
    }

    static let takeOffName = "Take it off the desktop"

    /// The cross at its corner that takes it off the desktop, there while you point at the note.
    private var cross: some View {
        IconButton(symbol: "xmark", name: Self.takeOffName, size: 22) { takeOff() }
            .background(Circle().fill(.regularMaterial))
            .ridesOnSheet()
            .padding(5)
            .opacity(hovering && !lifted && burn == 0 ? 1 : 0)
    }

    /// Off the desktop at once. It stays in Listy's Sticky Notes, and for a few seconds one click brings it back.
    func takeOff() {
        guard burn == 0, !leaving else { return }
        Sounds.play(.toggleOff)
        withAnimation(.easeOut(duration: 0.15)) { leaving = true }
        runAfter(0.16) { offDesktop() }
    }

    private func offDesktop() {
        burnt()
        DeskUndo.shared.offer("Off the desktop", symbol: "eye.slash", label: "Hidden") { [notes, id] in notes.update(id) { $0.onDesktop = true } }
    }

    private func burnt() { notes.update(id) { $0.onDesktop = false } }

    func finishText() {
        guard burn == 0 else { return }
        Sounds.play(.lighter)
        burn = 0.001
        runAfter(NoteFire.catches) {
            Sounds.play(.burn)
            withAnimation(.easeIn(duration: NoteFire.seconds)) { burn = 1 }
        }
        runAfter(NoteFire.all) { offDesktop() }
    }
}

/// A designed note in your hand. Paper bends; frosted glass is stiff, so it only turns.
struct HeldNote: ViewModifier {
    let carrier: PaperCarrier
    let scale: CGFloat
    let bends: Bool

    func body(content: Content) -> some View {
        if bends {
            content.modifier(HeldSheet(carrier: carrier, scale: scale))
        } else {
            content.modifier(HeldTurn(carrier: carrier, scale: scale))
        }
    }
}

/// Two short strokes across a note's bottom-right corner: drag here to resize it.
struct ResizeCorner: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.move(to: CGPoint(x: r.midX + 0.5, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY + 0.5))
        return p
    }
}

/// How a note looks, on the desktop and in the gallery.
struct NoteCard: View {
    let note: StickyNote
    /// On the desktop (true) or a preview in the gallery (false).
    var live = false
    /// Whether its tape is off the wall, and what's carrying it (on the desktop, where it's tilted together with what's
    /// carrying it).
    var peel: CGFloat = 0
    var carrier: PaperCarrier? = nil
    /// Room around the paper for its shadow.
    static let edge: CGFloat = 14
    @EnvironmentObject var kitchen: Kitchen
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var notes: NotesStore

    private var s: NoteStyle { note.style }
    private var size: CGFloat { CGFloat(s.size) }

    private var hAlign: HorizontalAlignment { s.align == .center ? .center : .leading }
    private var frameAlign: Alignment { s.align == .center ? .top : .topLeading }

    var body: some View {
        VStack(alignment: hAlign, spacing: size * 0.6) {
            if s.header {
                HStack(spacing: Space.xs) {
                    Image(systemName: note.content.symbol).font(.system(size: size * 0.68, weight: .semibold))
                    Text(note.content.title.uppercased())
                        .font(.system(size: size * 0.66, weight: .semibold))
                        .tracking(0.9)
                    Spacer(minLength: 0)
                    if let n = badge { Text(n).font(.system(size: size * 0.68, weight: .semibold).monospacedDigit()) }
                    if !s.sticker.isEmpty { Text(s.sticker).font(.system(size: size * 1.1)) }
                }
                .opacity(0.62)
                .ridesOnSheet()
            }
            content
                .multilineTextAlignment(s.align == .center ? .center : .leading)
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: frameAlign)
                .clipped()
                .ridesOnSheet()
        }
        .foregroundStyle(s.ink)
        .padding(.horizontal, size)
        .padding(.top, s.tape ? size * 1.4 : size)
        .padding(.bottom, size)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .background(NotePaper(style: s, live: live, origin: CGPoint(x: Self.edge, y: Self.edge)))
        .overlay(alignment: .topTrailing) {
            if !s.header && !s.sticker.isEmpty {
                Text(s.sticker).font(.system(size: size * 1.6)).ridesOnSheet().padding(size * 0.5)
            }
        }
        .overlay(alignment: .top) {
            if s.tape {
                let seed = PaperTone.seed(note.id)
                if let carrier {
                    CarriedTape(carrier: carrier, seed: seed, lift: peel, way: store.config.tapeWay, drop: 2)
                } else {
                    NoteTape(seed: seed, drop: 2)
                }
            }
        }
        .rotationEffect(.degrees(carrier == nil ? s.tilt : 0))
        .shadow(color: .black.opacity(s.shadow ? 0.16 : 0), radius: 1.6, x: 0, y: 1)
        .shadow(color: .black.opacity(s.shadow ? 0.18 : 0), radius: 11, x: 0, y: 7)
        .padding(Self.edge)
    }

    private var cal: Calendar { store.calendar }
    private var fmt: Fmt { Fmt(tz: store.timeZone) }

    private var badge: String? {
        switch note.content {
        case .exams: return kitchen.exams.isEmpty ? nil : "\(kitchen.exams.count)"
        case .anytime: return kitchen.anytime.isEmpty ? nil : "\(kitchen.anytime.count)"
        default: return nil
        }
    }

    @ViewBuilder
    private var content: some View {
        switch note.content {
        case .today:
            lines(kitchen.today + kitchen.tomorrow, empty: "Nothing due today or tomorrow.")
        case .exams:
            examsView
        case .anytime:
            lines(kitchen.anytime, empty: "No open activities without a date.", showWhen: false)
        case .week:
            weekView
        case .focus:
            FocusFace(style: s, live: live)
        case .text:
            textView
        }
    }

    /// What a note with nothing on it says. (Its own words only when everything could be read.)
    private func nothing(_ words: String) -> String {
        let why = EmptyReason.now(engine: engine, store: store)
        return why == .clear ? words : why.title
    }

    /// As many items as fit on the paper (up to your limit), then "+3 more", so nothing is ever cut off mid-line.
    private func lines(_ all: [DeadlineGroup], empty: String, showWhen: Bool = true) -> some View {
        let m = min(8, max(1, s.maxItems))
        return ViewThatFits(in: .vertical) {
            lineList(all, limit: min(m, 8), empty: empty, showWhen: showWhen)
            lineList(all, limit: min(m, 7), empty: empty, showWhen: showWhen)
            lineList(all, limit: min(m, 6), empty: empty, showWhen: showWhen)
            lineList(all, limit: min(m, 5), empty: empty, showWhen: showWhen)
            lineList(all, limit: min(m, 4), empty: empty, showWhen: showWhen)
            lineList(all, limit: min(m, 3), empty: empty, showWhen: showWhen)
            lineList(all, limit: min(m, 2), empty: empty, showWhen: showWhen)
            lineList(all, limit: 1, empty: empty, showWhen: showWhen)
        }
    }

    @ViewBuilder
    private var bulletMark: some View {
        switch s.bullet {
        case .dot: Circle().fill(s.ink.opacity(0.5)).frame(width: size * 0.32, height: size * 0.32)
        case .circle: Circle().strokeBorder(s.ink.opacity(0.5), lineWidth: 1.2).frame(width: size * 0.62, height: size * 0.62)
        case .dash: Capsule().fill(s.ink.opacity(0.5)).frame(width: size * 0.5, height: 1.5)
        case .blank: EmptyView()
        }
    }

    private func lineList(_ all: [DeadlineGroup], limit: Int, empty: String, showWhen: Bool) -> some View {
        let list = Array(all.prefix(limit))
        return VStack(alignment: hAlign, spacing: size * s.spacing.factor) {
            if list.isEmpty {
                Text(nothing(empty)).font(s.font.font(size)).opacity(0.75)
            }
            ForEach(list) { g in
                HStack(alignment: .firstTextBaseline, spacing: size * 0.4) {
                    if live {
                        // On the desktop each task has a box to tick: Done, and with a rail it goes on the spike.
                        HandCheckButton(ink: s.ink, tickInk: Ink.red, size: size * 1.05, help: "Done: \(g.title)", action: { finish(g) })
                            .padding(-6)
                            .alignmentGuide(.firstTextBaseline) { d in d.height * 0.78 }
                    } else if s.align == .leading {
                        bulletMark
                    }
                    VStack(alignment: hAlign, spacing: 1) {
                        Text(g.title).font(s.font.font(size, bold: true)).lineLimit(2)
                        if s.details {
                            if showWhen {
                                Text(metaLine(g.course, Countdown.text(to: g.due(cal: cal))))
                                    .font(s.font.font(size * 0.78))
                                    .opacity(0.68)
                                    .lineLimit(1)
                            } else if let c = g.course {
                                Text(c).font(s.font.font(size * 0.78)).opacity(0.68)
                            }
                        }
                    }
                }
            }
            if all.count > list.count {
                Text("+\(all.count - list.count) more").font(s.font.font(size * 0.78, bold: true)).opacity(0.55)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Done from a note on the desktop.
    private func finish(_ g: DeadlineGroup) {
        guard let c = AppModel.shared.completions, !c.isDone(g) else { return }
        c.toggle(g, cal: cal, spike: AppModel.shared.hasRail)
        let key = g.taskKey
        DeskUndo.shared.offer(g.title) { c.undo(key) }
    }

    private var examsView: some View {
        VStack(alignment: hAlign, spacing: size * 0.5) {
            if let first = kitchen.exams.first {
                let days = max(0, cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: first.start)).day ?? 0)
                HStack(alignment: .firstTextBaseline, spacing: size * 0.4) {
                    Text("\(days)").font(.system(size: size * 3, weight: .semibold, design: .rounded))
                    Text(days == 1 ? "day to go" : "days to go").font(s.font.font(size * 0.9)).opacity(0.75)
                }
                Text(metaLine(first.course, first.title)).font(s.font.font(size, bold: true)).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                ViewThatFits(in: .vertical) {
                    laterExams(3)
                    laterExams(2)
                    laterExams(1)
                    Color.clear.frame(height: 0)
                }
            } else {
                Text(nothing("No quizzes or exams coming up.")).font(s.font.font(size)).opacity(0.75)
            }
        }
    }

    private func laterExams(_ n: Int) -> some View {
        VStack(alignment: .leading, spacing: size * 0.5) {
            ForEach(Array(kitchen.exams.dropFirst().prefix(n))) { g in
                Text(metaLine(g.course, g.title) + " · " + fmt.string(g.start, "MMM d"))
                    .font(s.font.font(size * 0.8))
                    .opacity(0.75)
                    .lineLimit(1)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var weekView: some View {
        let o = kitchen.overview
        let done = Double(o.completed.count), total = Double(max(o.total, 1))
        return HStack(spacing: size) {
            ZStack {
                Circle().stroke(s.ink.opacity(0.15), lineWidth: size * 0.5)
                Circle().trim(from: 0, to: done / total)
                    .stroke(s.ink.opacity(0.8), style: StrokeStyle(lineWidth: size * 0.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(o.completed.count)/\(o.total)").font(.system(size: size, weight: .bold, design: .rounded))
            }
            .frame(width: size * 5, height: size * 5)
            VStack(alignment: .leading, spacing: size * 0.3) {
                Text("\(o.pending.count) to do").font(s.font.font(size, bold: true))
                Text("\(o.missing.count) missed").font(s.font.font(size * 0.85)).opacity(0.75)
                Text(store.config.overviewRange.title).font(s.font.font(size * 0.75)).opacity(0.6)
            }
        }
    }

    @ViewBuilder
    private var textView: some View {
        if live, let b = notes.binding(note.id) {
            TextEditor(text: b.text)
                .font(s.font.font(size))
                .scrollContentBackground(.hidden)
                .scrollIndicators(.never)
                .background(Color.clear)
                .foregroundStyle(s.ink)
        } else {
            Text(note.text.isEmpty ? "Write anything here." : note.text)
                .font(s.font.font(size))
                .lineLimit(8)
        }
    }
}

/// The focus timer on a note. (A view of its own: it changes every second, and the other notes don't have to.)
private struct FocusFace: View {
    let style: NoteStyle
    let live: Bool
    @EnvironmentObject var cook: CookTimer

    var body: some View {
        let size = CGFloat(style.size)
        VStack(alignment: .leading, spacing: size * 0.4) {
            Text(CookTimer.clock(cook.isIdle ? cook.total : cook.left))
                .font(.system(size: size * 2.6, weight: .heavy, design: .rounded).monospacedDigit())
            Text(cook.finished ? "Time's up" : (cook.ticketTitle ?? (cook.running ? "Focusing" : "Ready when you are")))
                .font(style.font.font(size * 0.85))
                .opacity(0.75)
                .lineLimit(1)
            if live {
                Button(cook.running ? "Pause" : (cook.finished ? "Again" : "Start")) {
                    if cook.running { cook.pause() } else { cook.start() }
                }
                .buttonStyle(.plain)
                .font(.system(size: size * 0.85, weight: .bold, design: .rounded))
                .padding(.horizontal, size * 0.8)
                .padding(.vertical, size * 0.25)
                .background(style.ink.opacity(0.12), in: Capsule())
            }
        }
    }
}
