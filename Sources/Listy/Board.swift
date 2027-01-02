import SwiftUI

// MARK: - Where notes sit

/// Where a sticky note sits on the Today board: its center as fractions of the board's width and height,
/// its paper color and how much it leans.
struct BoardSpot: Codable, Hashable {
    var x: Double
    var y: Double
    var paper: UInt32
    var tilt: Double
}

/// Board math with no views in it, so it can be tested.
enum BoardLayout {
    static let note = CGSize(width: 158, height: 132)
    static let height: CGFloat = 300
    /// Soft pastels, matching the desktop notes.
    static let papers: [UInt32] = PostIt.all
    static let tilts: [Double] = [-2.4, 1.8, -1.1, 2.6, -0.5, 1.2]

    static func paperName(_ c: UInt32) -> String {
        switch c {
        case PostIt.canary, 0xFFF1B8: return "Yellow"
        case PostIt.pink, 0xF9DCE1: return "Pink"
        case PostIt.blue, 0xDCE8F7: return "Blue"
        case PostIt.green, 0xDCEFD9: return "Green"
        case PostIt.lilac, 0xE7E1F7: return "Lilac"
        default: return "Orange"
        }
    }

    /// A free place for a new note: the first spot on a loose grid that no note covers yet.
    static func free(among taken: [BoardSpot], seed: Int) -> BoardSpot {
        let paper = papers[abs(seed) % papers.count]
        let tilt = tilts[abs(seed) % tilts.count]
        for y in [0.28, 0.72] {
            for x in [0.1, 0.3, 0.5, 0.7, 0.9] where !taken.contains(where: { abs($0.x - x) < 0.1 && abs($0.y - y) < 0.22 }) {
                return BoardSpot(x: x, y: y, paper: paper, tilt: tilt)
            }
        }
        // A full board: stack them, a little apart.
        return BoardSpot(x: 0.15 + Double(abs(seed) % 8) * 0.1, y: 0.5, paper: paper, tilt: tilt)
    }

    /// The note's center in points, kept inside the board.
    static func center(_ s: BoardSpot, in size: CGSize) -> CGPoint {
        let w = note.width / 2 + 6, h = note.height / 2 + 6
        let x = min(max(s.x * size.width, w), max(w, size.width - w))
        let y = min(max(s.y * size.height, h), max(h, size.height - h))
        return CGPoint(x: x, y: y)
    }

    /// Where a note dropped at `point` is saved (as fractions, inside the board).
    static func spot(_ old: BoardSpot, droppedAt point: CGPoint, in size: CGSize) -> BoardSpot {
        var s = old
        let inside = center(BoardSpot(x: Double(point.x / max(size.width, 1)), y: Double(point.y / max(size.height, 1)),
                                      paper: old.paper, tilt: old.tilt), in: size)
        s.x = Double(inside.x / max(size.width, 1))
        s.y = Double(inside.y / max(size.height, 1))
        return s
    }
}

/// A note's text: the first line is the task's title, the rest is its note.
enum BoardText {
    static func words(_ text: String) -> (title: String, note: String?) {
        let lines = text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: .newlines)
        let title = (lines.first ?? "").trimmingCharacters(in: .whitespaces)
        let rest = lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return (title, rest.isEmpty ? nil : rest)
    }

    static func join(title: String, note: String?) -> String {
        guard let n = note?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty else { return title }
        return title + "\n" + n
    }
}

// MARK: - The board

/// Task notes on the Today page. Each note is one of your tasks: it's on the Tasks rail too, and on your Mac's
/// desktop if you like. Done burns a note where it's stuck.
struct TodayBoard: View {
    @Binding var selection: DeadlineGroup?
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var completions: CompletionStore
    @EnvironmentObject var store: ConfigStore

    /// A new note that isn't saved yet (it's saved once it has words).
    @State private var draft: ManualTask?
    /// The note being typed in.
    @State private var editing: String?
    @State private var text = ""
    @State private var crumpling: Set<String> = []
    @State private var burning: [String: CGFloat] = [:]
    @State private var finishedKey: String?
    @State private var finishedText = ""
    @State private var board = BoardSize()
    @State private var surface = Surface()

    /// The board as macOS sees it, to scroll the page to a note on it.
    private final class Surface { weak var view: NSView? }

    private struct SurfaceReader: NSViewRepresentable {
        let surface: Surface

        final class Spot: NSView {
            override var isFlipped: Bool { true }
            override func hitTest(_ point: NSPoint) -> NSView? { nil }
        }

        func makeNSView(context: Context) -> NSView {
            let v = Spot()
            surface.view = v
            return v
        }

        func updateNSView(_ v: NSView, context: Context) {}
    }

    var body: some View {
        let shown = notes
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeading(title: "Sticky notes", symbol: "note.text") {
                if finishedKey != nil {
                    HStack(spacing: Space.s) {
                        Image(systemName: "flame.fill").foregroundStyle(Theme.soon).accessibilityLabel("Done")
                        Text(finishedText).lineLimit(1).truncationMode(.middle)
                        IconButton(symbol: "arrow.uturn.backward", name: "Undo", size: 28, action: undoFinish)
                    }
                    .font(.callout)
                    .transition(.opacity.combined(with: .move(edge: .trailing)))
                }
                IconButton(symbol: "plus", name: "New note (it's a task too)", action: addNote)
            }
            NoteSpots {
                BoardSurface()
                    .background(SurfaceReader(surface: surface))
                    .contentShape(Rectangle())
                    .onTapGesture { if editing != nil { commit() } }
                    .contextMenu { boardMenu }
                if shown.isEmpty && draft == nil {
                    VStack(spacing: Space.xs) {
                        Image(systemName: "note.text.badge.plus").font(.system(size: 22)).foregroundStyle(.tertiary)
                        Text("Add a note for anything you need to do.").font(.callout).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
                }
                ForEach(shown) { note($0) }
                // (In a loop, so that the next new note is one of its own. Otherwise it takes over what was going on on the last.)
                ForEach(draft.map { [$0] } ?? []) { note($0) }
            }
            .coordinateSpace(.named(BoardNoteView.space))
            .onGeometryChange(for: CGSize.self) { $0.size } action: { board.size = $0 }
            .frame(height: BoardLayout.height)
        }
        .card()
        .animation(.easeOut(duration: 0.2), value: finishedKey)
        // (You went to another page, or Listy is closing: what you wrote is kept, and what burns is done.)
        .onDisappear { commit() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            commit()
            for id in burning.keys {
                if let t = engine.manualTask(id: id) { _ = TaskNotes.finish(t, engine: engine, completions: completions, store: store) }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .listyDemoFinish)) { _ in
            // (With the desktop on, the demo's Done is for the desktop's first note instead.)
            if engine.demo, !store.config.taskNotesOnDesktop, let first = notes.first { finish(first) }
        }
    }

    var boardMenu: some View {
        Button(action: addNote) { Label("New note", systemImage: "plus") }
    }

    func note(_ t: ManualTask) -> some View {
        // (A repeating task shows its next open date, not its very first.)
        let t = TaskNotes.dated(t, engine: engine, completions: completions, config: store.config)
        return BoardNoteView(
            task: t, board: board,
            editing: editing == t.id, crumpling: crumpling.contains(t.id), burn: burning[t.id] ?? 0,
            way: store.config.tapeWay,
            dueText: TaskNotes.dueText(t, tz: store.timeZone), text: $text,
            onEdit: { begin(t) },
            onSave: { commit(t.id) },
            onMove: { engine.setBoardSpot(t.id, $0) },
            onDone: { finish(t) },
            onRecolor: { color in
                guard var s = t.board else { return }
                s.paper = color
                engine.setBoardSpot(t.id, s)
            },
            onDue: { setDue(t, $0) },
            onOpen: { selection = TaskNotes.group(for: t, engine: engine, completions: completions, config: store.config) },
            onUnpin: { engine.setBoardSpot(t.id, nil) },
            onDelete: { delete(t) }
        )
    }

    // MARK: Which notes

    /// Notes for tasks that aren't done yet.
    var notes: [ManualTask] { TaskNotes.open(engine: engine, completions: completions) }

    // MARK: Changes

    func addNote() {
        if editing != nil { commit() }
        var t = ManualTask.blank(cal: store.calendar)
        t.noDueDate = true
        t.kind = "To-do"
        t.board = BoardLayout.free(among: notes.compactMap(\.board), seed: engine.manualTasks.count)
        Sounds.play(.peel)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { draft = t }
        text = ""
        editing = t.id
        // In a small window the board's lower half is below the edge: the page comes up, so you see what you write.
        if let spot = t.board, let v = surface.view {
            let at = BoardLayout.center(spot, in: v.bounds.size), note = BoardLayout.note
            v.scrollToVisible(NSRect(x: at.x - note.width / 2, y: at.y - note.height / 2, width: note.width, height: note.height).insetBy(dx: 0, dy: -24))
        }
    }

    func begin(_ t: ManualTask) {
        guard editing != t.id else { return }
        if editing != nil { commit() }
        text = BoardText.join(title: t.title, note: t.note)
        editing = t.id
    }

    /// Saves what was typed. A new note with no words is thrown away; an emptied note keeps its old words. (`only`: just if it's
    /// this note you're writing on. By the time it asks, you may be on the next one.)
    func commit(_ only: String? = nil) {
        guard let id = editing, only == nil || only == id else { return }
        editing = nil
        if let d = draft, d.id == id {
            draft = nil
            if let new = TaskNotes.written(text, on: d, engine: engine, store: store) { engine.saveManual(new) } else if engine.demo { Demo.log("blank note thrown away") }
            return
        }
        guard let t = engine.manualTask(id: id), let new = TaskNotes.written(text, on: t, engine: engine, store: store) else { return }
        guard t.title != new.title || (t.note ?? "") != (new.note ?? "") else { return }
        engine.saveManual(new)
    }

    func setDue(_ t: ManualTask, _ date: Date?) {
        guard engine.manualTask(id: t.id) != nil else { return }
        CardState.move(TaskNotes.group(for: t, engine: engine, completions: completions, config: store.config).taskKey, to: date)
    }

    /// Done: the note burns away.
    func finish(_ t: ManualTask) {
        guard !crumpling.contains(t.id), burning[t.id] == nil else { return }
        if editing == t.id { commit() }
        // As it is now, with what you've just written. (A new note with no words is gone, so there's nothing to be done with.)
        guard let now = engine.manualTask(id: t.id) else { return }
        guard !TaskNotes.isBlank(now) else { return engine.deleteManual(id: t.id) }
        Sounds.play(.lighter)
        burning[t.id] = 0.001
        runAfter(NoteFire.catches) {
            Sounds.play(.burn)
            withAnimation(.fire(NoteFire.seconds)) { burning[t.id] = 1 }
        }
        runAfter(NoteFire.all) {
            let key = TaskNotes.finish(now, engine: engine, completions: completions, store: store)
            burning[t.id] = nil
            finishedKey = key
            finishedText = now.title
            runAfter(6) { if finishedKey == key { finishedKey = nil } }
        }
    }

    func undoFinish() {
        guard let key = finishedKey else { return }
        completions.undo(key)
        finishedKey = nil
    }

    func delete(_ t: ManualTask) {
        if editing == t.id { editing = nil }
        Sounds.play(.crumple)
        withAnimation(.easeIn(duration: Crumpled.seconds)) { _ = crumpling.insert(t.id) }
        runAfter(Crumpled.seconds + 0.02) {
            crumpling.remove(t.id)
            if draft?.id == t.id { draft = nil }
            guard let now = engine.manualTask(id: t.id) else { return }
            AppModel.shared.delete(TaskNotes.group(for: now, engine: engine, completions: completions, config: store.config), quietly: true)
        }
    }
}

/// How big the board is, for the note in your hand. (Not a part of what's drawn: when the window gets wider the notes only
/// move, and nothing on them has to be drawn again.)
@MainActor
final class BoardSize {
    var size = CGSize(width: 600, height: BoardLayout.height)
}

/// Puts each note where it was stuck up, as parts of the board's width and height. Everything else is as big as the board.
struct NoteSpots: Layout {
    struct Spot: LayoutValueKey { static let defaultValue: BoardSpot? = nil }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 600, height: BoardLayout.height))
    }

    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for v in subviews {
            guard let spot = v[Spot.self] else {
                v.place(at: b.origin, proposal: ProposedViewSize(b.size))
                continue
            }
            let c = BoardLayout.center(spot, in: b.size)
            v.place(at: CGPoint(x: b.minX + c.x, y: b.minY + c.y), anchor: .center, proposal: .unspecified)
        }
    }
}

/// The board itself: a soft dotted surface.
struct BoardSurface: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var scale

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
        shape
            .fill(scheme == .dark ? Color.white.opacity(0.035) : Color.black.opacity(0.025))
            .overlay {
                if let dot = Self.dot(dark: scheme == .dark, scale) {
                    Image(decorative: dot, scale: scale).resizable(resizingMode: .tile).clipShape(shape)
                }
            }
            .overlay(shape.strokeBorder(Theme.hairline))
    }

    /// One dot and the room around it, repeated all over the board.
    private static func dot(dark: Bool, _ scale: CGFloat) -> CGImage? {
        Kept.shared.picture("board dot, \(dark ? "dark" : "light"), \(scale)") {
            Easel.picture(CGSize(width: 22, height: 22), air: EdgeInsets(), scale: scale) {
                $0.fill(Easel.circle(2.4, at: CGPoint(x: 11, y: 11)), dark ? 0xFFFFFF : 0, 0.0765)
            }
        }
    }
}

// MARK: - One note on the board

struct BoardNoteView: View {
    static let space = "today-board"
    let task: ManualTask
    let board: BoardSize
    let editing: Bool
    let crumpling: Bool
    let burn: CGFloat
    /// How its tape comes off the board.
    let way: TapeWay
    let dueText: String?
    @Binding var text: String
    let onEdit: () -> Void
    let onSave: () -> Void
    let onMove: (BoardSpot) -> Void
    let onDone: () -> Void
    let onRecolor: (UInt32) -> Void
    let onDue: (Date?) -> Void
    let onOpen: () -> Void
    let onUnpin: () -> Void
    let onDelete: () -> Void

    @State private var drag: CGSize = .zero
    @State private var lifted = false
    @State private var pressed = false
    @State private var hovering = false
    @State private var pickingDue = false
    @State private var dueDraft = Date()
    /// What the bubble showed first, or what's been saved from it.
    @State private var dueWas = Date()
    /// Bends and swings the note while it's carried, and whether its tape is off the board.
    @State private var carrier = PaperCarrier(paper: BoardLayout.note, room: CGSize(width: 110, height: 110), lean: PaperSwing.noteLean, curl: PaperSwing.noteCurl)
    @State private var peel: CGFloat = 0
    /// Whether the mouse is down on it. (It goes back to false even if the drag is cut short.)
    @GestureState private var dragging = false

    var spot: BoardSpot { task.board ?? BoardSpot(x: 0.5, y: 0.5, paper: BoardLayout.papers[0], tilt: 0) }

    var body: some View {
        let scale: CGFloat = lifted ? 1.06 : (pressed ? 0.975 : 1)
        let angle: Double = lifted ? spot.tilt * 0.3 : spot.tilt
        let seed: Int = PaperTone.seed(task.id)
        let layer: Double = lifted ? 30 : (editing ? 20 : 0)
        let mask: GestureMask = editing ? .subviews : .all
        let urgent: Bool = !task.isUndated && task.due.timeIntervalSinceNow < 86_400
        StickyFace(
            paper: spot.paper, header: task.course, title: task.title, note: task.note, due: dueText, dueUrgent: urgent,
            lifted: lifted, editing: editing, text: $text, onSave: onSave, compact: true, onDone: onDone
        )
        .frame(width: BoardLayout.note.width, height: BoardLayout.note.height)
        .overlay(alignment: .top) {
            // (If you peel it, its end lifts a little under your pointer.)
            CarriedTape(carrier: carrier, seed: seed, lift: hovering && !editing ? max(peel, way.hover) : peel, way: way, scale: 0.78)
        }
        .modifier(HeldSheet(carrier: carrier, scale: scale))
        .modifier(BurnAway(progress: burn, seed: seed))
        .modifier(Crumpled(progress: crumpling ? 1 : 0, paper: Color(hex: spot.paper), seed: seed))
        .rotationEffect(.degrees(angle))
        .contentShape(Rectangle())
        // One click to write on it; press and drag to move it.
        .gesture(moveGesture.exclusively(before: TapGesture().onEnded { if !editing { onEdit() } }), including: mask)
        .onChange(of: dragging) { _, down in if !down { putDown() } }
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
        .contextMenu { menu }
        .bubble($pickingDue, save: saveDue, drop: { dueDraft = dueWas }) { duePicker }
        // (macOS's own calendar lies over the ✓. So a day you've picked is kept when you click away too, only not with Esc.)
        .onChange(of: pickingDue) { _, up in if !up, dueDraft != dueWas { onDue(dueDraft) } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Task note: \(task.title)")
        .offset(drag)
        .zIndex(layer)
        .transition(.scale(scale: 0.6).combined(with: .opacity))
        // Deleted: it comes off the board with its tape, and is scrunched up.
        .onChange(of: crumpling) { _, on in withAnimation(.easeOut(duration: 0.14)) { peel = on ? TapeSpot.held : 0 } }
        .layoutValue(key: NoteSpots.Spot.self, value: spot)
    }

    @ViewBuilder var menu: some View {
        Button { onDone() } label: { Label("Done", systemImage: "checkmark") }
        Button { onEdit() } label: { Label("Edit", systemImage: "pencil") }
        Button {
            dueDraft = task.isUndated ? ManualTask.blank(cal: Countdown.calendar).due : task.due
            dueWas = dueDraft
            pickingDue = true
        } label: { Label("Due…", systemImage: "calendar") }
        Menu {
            ForEach(BoardLayout.papers, id: \.self) { c in
                Button(BoardLayout.paperName(c)) { onRecolor(c) }
            }
        } label: { Label("Color", systemImage: "paintpalette") }
        Button { onOpen() } label: { Label("Details", systemImage: "info.circle") }
        Divider()
        Button { onUnpin() } label: { Label("Take off the board", systemImage: "pin.slash") }
        Button(role: .destructive) { onDelete() } label: { Label("Delete", systemImage: "trash") }
    }

    var duePicker: some View {
        HStack(spacing: Space.s) {
            DuePicker(due: $dueDraft, dayOnly: task.allDay && !task.isUndated)
            if !task.isUndated {
                IconButton(symbol: "infinity", name: "No due date", size: 28) {
                    onDue(nil)
                    dueWas = dueDraft
                    pickingDue = false
                }
            }
            IconButton(symbol: "checkmark", name: "Save", prominent: true, size: 28, action: saveDue)
        }
        .padding(Space.m)
    }

    private func saveDue() {
        onDue(dueDraft)
        dueWas = dueDraft
        pickingDue = false
    }

    // MARK: Moving

    /// Press and drag: the note comes away with its tape and swings from your pointer; let go and it's taped up where it
    /// is.
    var moveGesture: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(Self.space))
            .updating($dragging) { _, down, _ in down = true }
            .onChanged { v in
                if !lifted {
                    let size = BoardLayout.note, center = BoardLayout.center(spot, in: board.size)
                    carrier.grab(grip: CGPoint(x: min(max(v.startLocation.x - center.x + size.width / 2, 0), size.width),
                                               y: min(max(v.startLocation.y - center.y + size.height / 2, 0), size.height)),
                                 jolt: way.jolt, clings: way.peels) {
                        Sounds.play(.peel)
                        peel = TapeSpot.held
                    }
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.72)) { lifted = true }
                }
                drag = v.translation
                carrier.follow()
            }
            .onEnded { v in
                let center = BoardLayout.center(spot, in: board.size)
                let dropped = CGPoint(x: center.x + v.translation.width, y: center.y + v.translation.height)
                onMove(BoardLayout.spot(spot, droppedAt: dropped, in: board.size))
                putDown()
            }
    }

    /// Stuck up again by its tape; the rest of it flaps until it's still.
    func putDown() {
        guard lifted else { return }
        let cameOff = peel > 0.01
        drag = .zero
        carrier.letGo(hang: CGPoint(x: BoardLayout.note.width / 2, y: 2))
        withAnimation(.spring(response: 0.26, dampingFraction: 0.7)) { lifted = false }
        withAnimation(.easeInOut(duration: 0.16)) { peel = 0 }
        guard cameOff else { return }
        runAfter(0.13) {
            guard !lifted else { return }
            Sounds.play(.stick)
            withAnimation(.easeOut(duration: 0.08)) { pressed = true }
            runAfter(0.09) { withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { pressed = false } }
        }
    }
}
