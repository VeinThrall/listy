import SwiftUI
import AppKit
import Combine

// MARK: - Settings

/// How task notes look, on the Today board and on your Mac's desktop.
enum TaskNoteLook: String, Codable, CaseIterable, Identifiable {
    /// A sticky note: Done crumples it, and its ticket goes on the spike.
    case sticky
    /// An order ticket: Done burns it away.
    case ticket

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sticky: return "Sticky notes"
        case .ticket: return "Order tickets"
        }
    }

    var short: String {
        switch self {
        case .sticky: return "Sticky"
        case .ticket: return "Ticket"
        }
    }

    var symbol: String {
        switch self {
        case .sticky: return "note.text"
        case .ticket: return "ticket"
        }
    }
}

/// Where a task note sits on your Mac's desktop: its window's bottom-left corner, in screen points.
struct DeskSpot: Codable, Hashable {
    var x: Double
    var y: Double
}

// MARK: - Which tasks are notes

/// Task notes are your own tasks pinned to the board. The same notes show on Today and on the desktop.
@MainActor
enum TaskNotes {
    /// Pinned tasks that aren't done yet.
    static func open(engine: SyncEngine, completions: CompletionStore) -> [ManualTask] {
        engine.manualTasks.filter { $0.board != nil && !isFinished($0, engine: engine, completions: completions) }
    }

    static func groups(for t: ManualTask, engine: SyncEngine) -> [DeadlineGroup] {
        (engine.groups + engine.anytime).filter { g in
            g.entries.contains { $0.source == .manual && ManualTask.seriesID(of: $0.id) == t.id }
        }
    }

    /// The ticket a note stands for (its next open date, for a repeating task).
    static func group(for t: ManualTask, engine: SyncEngine, completions: CompletionStore, config: Config) -> DeadlineGroup {
        if let g = groups(for: t, engine: engine).first(where: { !completions.isDone($0) }) { return g }
        return DeadlineGroup(entries: [t.entry(stations: Stations.list(config), at: t.due, id: t.id)])
    }

    static func isFinished(_ t: ManualTask, engine: SyncEngine, completions: CompletionStore) -> Bool {
        let gs = groups(for: t, engine: engine)
        if gs.isEmpty { return completions.isDone(key: t.id) }
        return gs.allSatisfy { completions.isDone($0) }
    }

    static func station(for t: ManualTask, config: Config) -> StationDef {
        let list = Stations.list(config)
        let g = DeadlineGroup(entries: [t.entry(stations: list, at: t.due, id: t.id)])
        return Stations.station(for: g, in: list)
    }

    /// "Thu 6:00 PM" this week, "Dec 28" later, nil with no due date.
    static func dueText(_ t: ManualTask, tz: TimeZone) -> String? {
        guard !t.isUndated else { return nil }
        let fmt = Fmt(tz: tz)
        let soon = t.due.timeIntervalSinceNow < 6 * 86_400
        let day = fmt.string(t.due, soon ? "EEE" : "MMM d")
        return t.allDay || !soon ? day : day + " " + fmt.time(t.due)
    }

    /// Marks the note's task done. A sticky note's ticket goes on the spike; a burned ticket is already gone.
    static func finish(_ t: ManualTask, look: TaskNoteLook, engine: SyncEngine, completions: CompletionStore, store: ConfigStore) -> String {
        let g = group(for: t, engine: engine, completions: completions, config: store.config)
        if !completions.isDone(g) { completions.toggle(g, cal: store.calendar, spike: look == .sticky) }
        return g.taskKey
    }

    /// A new note, pinned to the board (and so on the desktop, if that's on).
    static func newTask(engine: SyncEngine, cal: Calendar, title: String = "New note", desk: DeskSpot? = nil) -> ManualTask {
        var t = ManualTask.blank(cal: cal)
        t.title = title
        t.noDueDate = true
        t.kind = "To-do"
        let taken = engine.manualTasks.compactMap(\.board)
        t.board = BoardLayout.free(among: taken, seed: engine.manualTasks.count)
        t.desk = desk
        return t
    }
}

// MARK: - What a note looks like

/// One task note's face: a sticky note or an order ticket. Used on the Today board and on the desktop.
struct TaskNoteFace: View {
    let task: ManualTask
    let look: TaskNoteLook
    let station: StationDef
    let dueText: String?
    let countdown: String?
    let editing: Bool
    @Binding var text: String
    let hovering: Bool
    let lifted: Bool
    let onSave: () -> Void
    let onEdit: () -> Void
    let onDone: () -> Void

    var paperHex: UInt32 { look == .sticky ? (task.board?.paper ?? BoardLayout.papers[0]) : station.color }
    var ink: Color { StationColor.isDark(paperHex) ? Color.white : Color(hex: 0x2A2722) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            background
            if editing {
                NoteTextEditor(text: $text, ink: ink, bottom: look == .ticket ? 12 : 7, onSave: onSave)
            } else {
                words
            }
        }
        .overlay(alignment: .top) { topPiece }
        .overlay(alignment: .bottomTrailing) { if !editing { doneButton } }
        .overlay(alignment: .topTrailing) {
            if hovering && !editing && !lifted {
                Button(action: onEdit) {
                    Image(systemName: "pencil")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(ink.opacity(0.7))
                        .frame(width: 22, height: 22)
                        .background(ink.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .padding(look == .ticket ? 10 : 6)
                .help("Edit (or double-click the note)")
                .transition(.opacity)
            }
        }
    }

    // MARK: Paper

    @ViewBuilder var background: some View {
        if look == .sticky {
            ZStack {
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Color(hex: paperHex))
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(LinearGradient(colors: [Color.clear, Color.black.opacity(0.07)], startPoint: .center, endPoint: .bottomTrailing))
            }
        } else {
            ZStack(alignment: .top) {
                TicketShape(tooth: 5).fill(Color(hex: paperHex))
                Rectangle().fill(station.ink).frame(height: 3)
            }
        }
    }

    @ViewBuilder var topPiece: some View {
        if look == .sticky {
            Tape(lifted: lifted).offset(y: -9)
        } else {
            // The clip that holds an order ticket.
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .fill(Color(hex: 0x3A4047))
                .frame(width: 26, height: 8)
                .shadow(color: Color.black.opacity(0.25), radius: 1, y: 1)
                .offset(y: -4)
        }
    }

    // MARK: Words

    var words: some View {
        VStack(alignment: .leading, spacing: 4) {
            if look == .ticket {
                HStack(spacing: 4) {
                    Text(station.name.uppercased())
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(0.8)
                        .opacity(0.55)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if let c = countdown {
                        Text(c).font(.system(size: 10, weight: .semibold)).opacity(0.8).lineLimit(1)
                    }
                }
                .padding(.bottom, 2)
            }
            Text(task.title.isEmpty ? "New note" : task.title)
                .font(.system(size: 13.5, weight: .semibold, design: look == .sticky ? Font.Design.rounded : Font.Design.default))
                .lineLimit(3)
            if let n = task.note, !n.isEmpty {
                Text(n)
                    .font(.system(size: 11.5, design: look == .sticky ? Font.Design.rounded : Font.Design.default))
                    .opacity(0.72)
                    .lineLimit(look == .ticket ? 3 : 4)
            }
            Spacer(minLength: 0)
            if let d = dueText, look == .sticky {
                Label(d, systemImage: "bell")
                    .font(.system(size: 10.5, weight: .medium))
                    .opacity(0.65)
                    .lineLimit(1)
                    .padding(.trailing, 30)
            }
        }
        .foregroundStyle(ink)
        .padding(EdgeInsets(top: look == .ticket ? 13 : 16, leading: 12, bottom: look == .ticket ? 14 : 10, trailing: 12))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder var doneButton: some View {
        if look == .sticky {
            Button(action: onDone) {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(StationColor.isDark(paperHex) ? Color(hex: 0x2A2722) : Color.white)
                    .frame(width: 24, height: 24)
                    .background(StationColor.isDark(paperHex) ? Color.white : Theme.accent, in: Circle())
                    .shadow(color: Color.black.opacity(0.18), radius: 2, y: 1)
            }
            .buttonStyle(.plain)
            .opacity(hovering || lifted ? 1 : 0.55)
            .scaleEffect(hovering ? 1.06 : 1)
            .padding(8)
            .help("Done: crumple it and put it on the spike")
            .accessibilityLabel("Done")
        } else {
            Button(action: onDone) {
                Label("Done", systemImage: "checkmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(Theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.trailing, 10)
            .padding(.bottom, 13)
            .help("Done: the ticket burns")
        }
    }
}

/// Typing in a note. The first line becomes the title.
struct NoteTextEditor: View {
    @Binding var text: String
    let ink: Color
    let bottom: CGFloat
    let onSave: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            TextEditor(text: $text)
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .foregroundStyle(ink)
                .scrollContentBackground(.hidden)
                .focused($focused)
                .padding(EdgeInsets(top: 12, leading: 7, bottom: 0, trailing: 7))
            HStack {
                Text("First line is the title").font(.system(size: 9.5)).foregroundStyle(ink.opacity(0.45))
                Spacer(minLength: 0)
                Button("Save", action: onSave)
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ink)
                    .keyboardShortcut(.return, modifiers: [.command])
                    .help("Save (⌘Return)")
            }
            .padding(.horizontal, 10)
            .padding(.bottom, bottom)
        }
        .onAppear { runAfter(0.05) { focused = true } }
        .onChange(of: focused) { _, now in if !now { onSave() } }
        .onExitCommand(perform: onSave)
    }
}

// MARK: - Burning a ticket

/// Burns a view away from the bottom up: the paper chars, a line of flame climbs, and the burnt part falls away.
/// `progress` goes from 0 (whole) to 1 (gone).
struct BurnAway: ViewModifier, Animatable {
    var progress: CGFloat
    /// Sparks rising from the flames (left off for all but one slip on the spike).
    var embers: Bool = true

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let charred: CGFloat = min(1, progress * 1.3)
        let eaten: CGFloat = max(0, (progress - 0.3) / 0.7)
        let lit: Bool = progress > 0.01 && progress < 0.97
        return content
            .overlay {
                GeometryReader { geo in
                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        LinearGradient(colors: [Color(hex: 0xFFC46B).opacity(0.95), Color(hex: 0x5A3A22), Color.black.opacity(0.92)],
                                       startPoint: .top, endPoint: .bottom)
                            .frame(height: geo.size.height * charred)
                    }
                }
                .allowsHitTesting(false)
            }
            .mask {
                GeometryReader { geo in
                    VStack(spacing: 0) {
                        Rectangle().frame(height: geo.size.height * (1 - eaten))
                        Spacer(minLength: 0)
                    }
                }
            }
            .overlay(alignment: .topLeading) {
                GeometryReader { geo in
                    if lit {
                        FlameRow()
                            .frame(width: geo.size.width, height: 22)
                            .offset(y: geo.size.height * (1 - charred) - 18)
                        if embers {
                            Embers(active: true)
                                .offset(x: geo.size.width / 2 - 40, y: geo.size.height * (1 - charred) - 140)
                        }
                    }
                }
                .allowsHitTesting(false)
            }
    }
}

/// A row of little flames along the burning edge.
struct FlameRow: View {
    @State private var flicker = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<7, id: \.self) { i in
                flame(i)
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.14).repeatForever(autoreverses: true)) { flicker = true }
        }
    }

    func flame(_ i: Int) -> some View {
        let tall: Bool = (i % 2 == 0) == flicker
        let h: CGFloat = tall ? 20 : 13
        let w: CGFloat = i % 3 == 0 ? 12 : 9
        return Flame()
            .fill(RadialGradient(colors: [Color(hex: 0xFFF4C2), Color(hex: 0xFFB13B), Color(hex: 0xFF5E1A).opacity(0.8)],
                                 center: UnitPoint(x: 0.5, y: 0.8), startRadius: 1, endRadius: 14))
            .frame(width: w, height: h)
            .shadow(color: Color(hex: 0xFF8A2A).opacity(0.6), radius: 5)
            .frame(maxWidth: .infinity, alignment: .bottom)
            .frame(height: 22, alignment: .bottom)
    }
}

// MARK: - Notes on the desktop

extension Notification.Name {
    /// Demo screenshots only: the first task note is marked done.
    static let listyDemoFinish = Notification.Name("listyDemoFinish")
    /// Demo screenshots only: Done on the next ticket on the rail.
    static let listyDemoServe = Notification.Name("listyDemoServe")
}

/// Lets a note's view move its own window.
final class WindowRef {
    weak var window: NSWindow?
}

/// Shows each task note in its own small window on your Mac's desktop (behind your other windows).
/// Drag to move, double-click to edit, Done to finish. Positions are saved with the task.
@MainActor
final class TaskNoteWindows {
    static let noteSize = CGSize(width: 214, height: 176)
    /// Room around the note for its shadow and lift.
    static let margin: CGFloat = 28
    /// A note made from the menu bar or another note: it opens ready to type in.
    static var editOnOpen: Set<String> = []

    private var panels: [String: NotePanel] = [:]
    private var refs: [String: WindowRef] = [:]
    private var watch: AnyCancellable?
    private let engine: SyncEngine
    private let completions: CompletionStore
    private let store: ConfigStore
    private let wrap: (AnyView) -> AnyView

    init(engine: SyncEngine, completions: CompletionStore, store: ConfigStore, wrap: @escaping (AnyView) -> AnyView) {
        self.engine = engine
        self.completions = completions
        self.store = store
        self.wrap = wrap
    }

    func start() {
        let changes: [AnyPublisher<Void, Never>] = [
            engine.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            completions.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            store.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
        ]
        watch = Publishers.MergeMany(changes)
            .debounce(for: .milliseconds(60), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.sync() }
        sync()
    }

    func sync() {
        let wanted = store.config.taskNotesOnDesktop ? TaskNotes.open(engine: engine, completions: completions) : []
        let ids = Set(wanted.map(\.id))
        for (id, panel) in panels where !ids.contains(id) {
            panel.orderOut(nil)
            panels[id] = nil
            refs[id] = nil
        }
        for (i, t) in wanted.enumerated() where panels[t.id] == nil {
            open(t, index: i)
        }
    }

    /// Where a note goes the first time: along the top-left of the screen, in rows.
    static func defaultOrigin(index: Int) -> NSPoint {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let w = noteSize.width + margin * 2, h = noteSize.height + margin * 2
        let perRow = max(1, Int((screen.width - 80) / (w - 20)))
        let col = CGFloat(index % perRow), row = CGFloat(index / perRow)
        return NSPoint(x: screen.minX + 40 + col * (w - 20), y: screen.maxY - 30 - h - row * (h - 20))
    }

    private func open(_ t: ManualTask, index: Int) {
        let size = NSSize(width: Self.noteSize.width + Self.margin * 2, height: Self.noteSize.height + Self.margin * 2)
        var origin = t.desk.map { NSPoint(x: $0.x, y: $0.y) } ?? Self.defaultOrigin(index: index)
        // Keep it reachable if a screen was unplugged.
        let screens = NSScreen.screens.map(\.visibleFrame)
        if !screens.contains(where: { $0.intersects(NSRect(origin: origin, size: size).insetBy(dx: 60, dy: 60)) }) {
            origin = Self.defaultOrigin(index: index)
        }
        let p = NotePanel(contentRect: NSRect(origin: origin, size: size), styleMask: [.borderless, .nonactivatingPanel],
                          backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        p.level = NoteWindows.desktopLevel
        p.title = "Listy task note: \(t.title)"
        let ref = WindowRef()
        ref.window = p
        p.contentView = NSHostingView(rootView: wrap(AnyView(DeskTaskNote(id: t.id, window: ref))))
        p.orderFrontRegardless()
        panels[t.id] = p
        refs[t.id] = ref
    }
}

/// A task note on the desktop.
struct DeskTaskNote: View {
    let id: String
    let window: WindowRef
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var completions: CompletionStore
    @EnvironmentObject var store: ConfigStore

    @State private var editing = false
    @State private var text = ""
    @State private var hovering = false
    @State private var lifted = false
    @State private var pressed = false
    @State private var crumple = false
    @State private var burn: CGFloat = 0
    @State private var finishing = false
    @State private var dragStart: (mouse: NSPoint, origin: NSPoint)?
    @State private var pickingDue = false
    @State private var dueDraft = Date()

    var body: some View {
        if let t = engine.manualTask(id: id) {
            note(t)
        }
    }

    func note(_ t: ManualTask) -> some View {
        let look = store.config.taskNoteLook
        let station = TaskNotes.station(for: t, config: store.config)
        let countdown: String = t.isUndated ? "Anytime" : Countdown.text(to: t.due)
        let tilt: Double = look == .sticky ? (t.board?.tilt ?? 0) : 0
        let scale: CGFloat = crumple ? 0.1 : (lifted ? 1.06 : (pressed ? 0.97 : 1))
        let angle: Double = crumple ? tilt + 70 : (lifted ? tilt * 0.3 + 1.5 : tilt)
        let shade: Double = lifted ? 0.3 : 0.16
        let radius: CGFloat = lifted ? 16 : 4
        let drop: CGFloat = lifted ? 12 : 2
        let mask: GestureMask = editing ? .subviews : .all
        return TaskNoteFace(
            task: t, look: look, station: station, dueText: TaskNotes.dueText(t, tz: store.timeZone),
            countdown: countdown, editing: editing, text: $text, hovering: hovering, lifted: lifted,
            onSave: { save(t) }, onEdit: { begin(t) }, onDone: { finish(t, look: look) }
        )
        .frame(width: TaskNoteWindows.noteSize.width, height: TaskNoteWindows.noteSize.height)
        .modifier(BurnAway(progress: burn))
        .shadow(color: Color.black.opacity(shade), radius: radius, x: 0, y: drop)
        .scaleEffect(scale)
        .rotationEffect(.degrees(angle))
        .blur(radius: crumple ? 2 : 0)
        .opacity(crumple ? 0 : 1)
        .contentShape(Rectangle())
        .gesture(moveGesture(), including: mask)
        .onTapGesture(count: 2) { if !editing { begin(t) } }
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
        .contextMenu { menu(t, look: look) }
        .popover(isPresented: $pickingDue, arrowEdge: .bottom) { duePicker(t) }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onReceive(NotificationCenter.default.publisher(for: .listyDemoFinish)) { _ in
            if engine.demo, TaskNotes.open(engine: engine, completions: completions).first?.id == id { finish(t, look: look) }
        }
        .onAppear {
            if TaskNoteWindows.editOnOpen.remove(id) != nil {
                text = ""
                editing = true
                window.window?.makeKey()
            }
        }
    }

    // MARK: Moving the window

    /// Press and drag: the note peels off the desktop and lifts; let go and it sticks there.
    func moveGesture() -> some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .global)
            .onChanged { _ in
                guard let w = window.window else { return }
                let mouse = NSEvent.mouseLocation
                if dragStart == nil {
                    dragStart = (mouse, w.frame.origin)
                    Sounds.play(.peel)
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.68)) { lifted = true }
                }
                if let s = dragStart {
                    w.setFrameOrigin(NSPoint(x: s.origin.x + mouse.x - s.mouse.x, y: s.origin.y + mouse.y - s.mouse.y))
                }
            }
            .onEnded { _ in
                dragStart = nil
                if let w = window.window {
                    engine.setDeskSpot(id, DeskSpot(x: Double(w.frame.origin.x), y: Double(w.frame.origin.y)))
                }
                Sounds.play(.stick)
                withAnimation(.spring(response: 0.2, dampingFraction: 0.55)) {
                    lifted = false
                    pressed = true
                }
                runAfter(0.11) { withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { pressed = false } }
            }
    }

    // MARK: Editing

    func begin(_ t: ManualTask) {
        guard !editing else { return }
        text = BoardText.join(title: t.title, note: t.note)
        editing = true
        window.window?.makeKey()
    }

    func save(_ t: ManualTask) {
        guard editing else { return }
        editing = false
        let words = BoardText.words(text)
        guard var task = engine.manualTask(id: id) else { return }
        if words.title.isEmpty {
            // A brand-new note left empty goes away; an emptied note keeps its old words.
            if task.title == "New note" && (task.note ?? "").isEmpty { engine.deleteManual(id: id) }
            return
        }
        guard task.title != words.title || (task.note ?? "") != (words.note ?? "") else { return }
        task.title = words.title
        task.note = words.note
        engine.saveManual(task)
    }

    // MARK: Done

    func finish(_ t: ManualTask, look: TaskNoteLook) {
        guard !finishing else { return }
        finishing = true
        if editing { save(t) }
        if look == .sticky {
            Sounds.play(.crumple)
            withAnimation(.easeIn(duration: 0.38)) { crumple = true }
            runAfter(0.42) { _ = TaskNotes.finish(t, look: look, engine: engine, completions: completions, store: store) }
        } else {
            Sounds.play(.lighter)
            runAfter(0.3) {
                Sounds.play(.burn)
                withAnimation(.easeIn(duration: 1.7)) { burn = 1 }
            }
            runAfter(2.1) { _ = TaskNotes.finish(t, look: look, engine: engine, completions: completions, store: store) }
        }
    }

    // MARK: Menu

    @ViewBuilder func menu(_ t: ManualTask, look: TaskNoteLook) -> some View {
        Button("Edit") { begin(t) }
        Button(look == .sticky ? "Done (crumple)" : "Done (burn)") { finish(t, look: look) }
        Divider()
        Button(t.isUndated ? "Remind me…" : "Change reminder…") {
            dueDraft = t.isUndated ? Date().addingTimeInterval(3600) : t.due
            pickingDue = true
        }
        Menu("Look") {
            ForEach(TaskNoteLook.allCases) { l in
                Button((l == look ? "✓ " : "") + l.title) { store.config.taskNoteLook = l }
            }
        }
        if look == .sticky {
            Menu("Color") {
                ForEach(BoardLayout.papers, id: \.self) { c in
                    Button(BoardLayout.paperName(c)) {
                        guard var s = t.board else { return }
                        s.paper = c
                        engine.setBoardSpot(id, s)
                    }
                }
            }
        }
        Divider()
        Button("New note") { newNote(near: t) }
        Button("Open in Listy") { AppModel.shared.show(.today) }
        Divider()
        Button("Take off the board (keep the task)") { engine.setBoardSpot(id, nil) }
        Button("Hide notes on the desktop") { store.config.taskNotesOnDesktop = false }
    }

    func newNote(near t: ManualTask) {
        var spot: DeskSpot?
        if let w = window.window { spot = DeskSpot(x: Double(w.frame.origin.x + 40), y: Double(w.frame.origin.y - 40)) }
        let n = TaskNotes.newTask(engine: engine, cal: store.calendar, desk: spot)
        TaskNoteWindows.editOnOpen.insert(n.id)
        engine.saveManual(n)
    }

    func duePicker(_ t: ManualTask) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Remind me").font(.headline)
            DatePicker("Due", selection: $dueDraft, displayedComponents: [.date, .hourAndMinute])
                .datePickerStyle(.field)
            HStack {
                Spacer()
                Button("Cancel") { pickingDue = false }
                Button("Save") {
                    if var task = engine.manualTask(id: id) {
                        task.noDueDate = false
                        task.allDay = false
                        task.due = dueDraft
                        engine.saveManual(task)
                    }
                    pickingDue = false
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(Space.l)
        .frame(width: 260)
    }
}
