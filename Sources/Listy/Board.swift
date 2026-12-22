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
/// desktop if you like. Pick how they look: sticky notes (Done crumples it onto the spike) or order tickets
/// (Done burns it).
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

    var look: TaskNoteLook { store.config.taskNoteLook }

    var body: some View {
        let shown = notes
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeading(title: look == .sticky ? "Sticky notes" : "Order tickets", symbol: look.symbol) {
                if finishedKey != nil {
                    HStack(spacing: Space.s) {
                        Image(systemName: look == .sticky ? "checkmark.circle.fill" : "flame.fill")
                            .foregroundStyle(look == .sticky ? Theme.accent : Theme.soon)
                        Text(finishedText).lineLimit(1).truncationMode(.middle)
                        Button("Undo", action: undoFinish)
                            .buttonStyle(.plain)
                            .foregroundStyle(Theme.ink)
                            .fontWeight(.semibold)
                    }
                    .font(.callout)
                    .transition(.opacity.combined(with: .move(edge: .trailing)))
                }
                lookPicker
                desktopSwitch
                Button(action: addNote) { Label("Note", systemImage: "plus") }
                    .buttonStyle(PillButtonStyle())
                    .help("New note. It's added to your Tasks too.")
            }
            GeometryReader { geo in
                ZStack(alignment: .topLeading) {
                    BoardSurface()
                        .contentShape(Rectangle())
                        .onTapGesture { if editing != nil { commit() } }
                    if shown.isEmpty && draft == nil {
                        VStack(spacing: Space.xs) {
                            Image(systemName: "note.text.badge.plus").font(.system(size: 22)).foregroundStyle(.tertiary)
                            Text("Add a note for anything you need to do.").font(.callout).foregroundStyle(.secondary)
                            Text(look == .sticky ? "Drag notes around. Double-click to edit. Done puts it on the spike."
                                                 : "Drag tickets around. Double-click to edit. Done burns it.")
                                .font(.caption).foregroundStyle(.tertiary)
                        }
                        .frame(width: geo.size.width, height: geo.size.height)
                        .allowsHitTesting(false)
                    }
                    ForEach(shown) { t in note(t, board: geo.size) }
                    if let d = draft { note(d, board: geo.size) }
                }
                .coordinateSpace(.named(BoardNoteView.space))
            }
            .frame(height: BoardLayout.height)
        }
        .card()
        .animation(.easeOut(duration: 0.2), value: finishedKey)
        .onReceive(NotificationCenter.default.publisher(for: .listyDemoFinish)) { _ in
            // (With the desktop on, the demo's Done is for the desktop's first note instead.)
            if engine.demo, !store.config.taskNotesOnDesktop, let first = notes.first { finish(first) }
        }
    }

    /// Sticky notes or order tickets, for this board. (On the desktop, notes are sticky notes and tickets hang on the rail.)
    var lookPicker: some View {
        Picker("Look", selection: $store.config.taskNoteLook) {
            ForEach(TaskNoteLook.allCases) { l in
                Text(l.short).tag(l)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
        .fixedSize()
        .help("Sticky notes crumple onto the spike when done; order tickets burn")
        .onChange(of: store.config.taskNoteLook) { _, _ in Sounds.play(.toggleOn) }
    }

    /// What your Mac's desktop shows: sticky notes, a rail, both, or nothing.
    var desktopSwitch: some View {
        Menu {
            Picker("On your desktop", selection: $store.config.deskChoice) {
                ForEach(DeskChoice.allCases) { c in
                    Label(c.title, systemImage: c.symbol).tag(c)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Label("Desktop: " + store.config.deskChoice.title, systemImage: "menubar.dock.rectangle")
        }
        .controlSize(.small)
        .fixedSize()
        .help("Show your tasks on your Mac's desktop: sticky notes, a rail, or both")
        .onChange(of: store.config.deskChoice) { _, c in Sounds.play(c == .off ? .toggleOff : .toggleOn) }
    }

    func note(_ t: ManualTask, board: CGSize) -> some View {
        BoardNoteView(
            task: t, board: board, look: look, station: TaskNotes.station(for: t, config: store.config),
            editing: editing == t.id, crumpling: crumpling.contains(t.id), burn: burning[t.id] ?? 0,
            dueText: TaskNotes.dueText(t, tz: store.timeZone), text: $text,
            onEdit: { begin(t) },
            onSave: commit,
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
    }

    func begin(_ t: ManualTask) {
        guard editing != t.id else { return }
        if editing != nil { commit() }
        text = BoardText.join(title: t.title, note: t.note)
        editing = t.id
    }

    /// Saves what was typed. A new note with no words is thrown away; an emptied note keeps its old words.
    func commit() {
        guard let id = editing else { return }
        editing = nil
        let words = BoardText.words(text)
        if var d = draft, d.id == id {
            draft = nil
            guard !words.title.isEmpty else { return }
            d.title = words.title
            d.note = words.note
            engine.saveManual(d)
            return
        }
        guard var t = engine.manualTask(id: id), !words.title.isEmpty else { return }
        guard t.title != words.title || (t.note ?? "") != (words.note ?? "") else { return }
        t.title = words.title
        t.note = words.note
        engine.saveManual(t)
    }

    func setDue(_ t: ManualTask, _ date: Date?) {
        guard var task = engine.manualTask(id: t.id) else { return }
        if let date {
            task.noDueDate = false
            task.allDay = false
            task.due = date
        } else {
            task.noDueDate = true
        }
        engine.saveManual(task)
    }

    /// Done: a sticky note crumples away and its ticket goes on the spike; an order ticket burns.
    func finish(_ t: ManualTask) {
        guard !crumpling.contains(t.id), burning[t.id] == nil else { return }
        if editing == t.id { commit() }
        let how = look
        let wait: Double
        if how == .sticky {
            Sounds.play(.crumple)
            withAnimation(.easeIn(duration: 0.38)) { _ = crumpling.insert(t.id) }
            wait = 0.42
        } else {
            Sounds.play(.lighter)
            burning[t.id] = 0.001
            runAfter(0.3) {
                Sounds.play(.burn)
                withAnimation(.easeIn(duration: 1.7)) { burning[t.id] = 1 }
            }
            wait = 2.1
        }
        runAfter(wait) {
            let key = TaskNotes.finish(t, look: how, engine: engine, completions: completions, store: store)
            crumpling.remove(t.id)
            burning[t.id] = nil
            finishedKey = key
            finishedText = how == .sticky ? "“\(t.title)” is on the spike" : "“\(t.title)” burned. Done!"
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
        withAnimation(.easeIn(duration: 0.3)) { _ = crumpling.insert(t.id) }
        runAfter(0.32) {
            crumpling.remove(t.id)
            engine.deleteManual(id: t.id)
        }
    }
}

/// The board itself: a soft dotted surface.
struct BoardSurface: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
            .fill(scheme == .dark ? Color.white.opacity(0.035) : Color.black.opacity(0.025))
            .overlay(
                PaperPattern(pattern: .dots)
                    .fill(Color.primary.opacity(0.09))
                    .clipShape(RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
            )
            .overlay(RoundedRectangle(cornerRadius: Radius.m, style: .continuous).strokeBorder(Theme.hairline))
    }
}

// MARK: - One note on the board

struct BoardNoteView: View {
    static let space = "today-board"
    let task: ManualTask
    let board: CGSize
    let look: TaskNoteLook
    let station: StationDef
    let editing: Bool
    let crumpling: Bool
    let burn: CGFloat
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
    /// Swings the note while it's carried, and how far its tape is peeled.
    @State private var carrier = PaperCarrier(paper: BoardLayout.note, room: CGSize(width: 90, height: 90), lean: 10, curl: 0)
    @State private var peel: CGFloat = 0

    var spot: BoardSpot { task.board ?? BoardSpot(x: 0.5, y: 0.5, paper: BoardLayout.papers[0], tilt: 0) }

    var body: some View {
        let center = BoardLayout.center(spot, in: board)
        let tilt: Double = look == .sticky ? spot.tilt : spot.tilt * 0.4
        let scale: CGFloat = lifted ? 1.06 : (pressed ? 0.975 : 1)
        let angle: Double = crumpling ? tilt + 70 : (lifted ? tilt * 0.3 : tilt)
        let shade: Double = lifted ? 0.26 : 0.13
        let blurRadius: CGFloat = lifted ? 18 : 3
        let lift: CGSize = lifted ? CGSize(width: 4, height: 16) : CGSize(width: 0, height: 2)
        let layer: Double = lifted ? 30 : (editing ? 20 : 0)
        let mask: GestureMask = editing ? .subviews : .all
        let countdown: String = task.isUndated ? "Anytime" : Countdown.text(to: task.due)
        TaskNoteFace(
            task: task, look: look, station: station, dueText: dueText, countdown: countdown,
            editing: editing, text: $text, hovering: hovering, lifted: lifted,
            onSave: onSave, onEdit: onEdit, onDone: onDone
        )
        .frame(width: BoardLayout.note.width, height: BoardLayout.note.height)
        .modifier(BurnAway(progress: burn, seed: PaperTone.seed(task.id)))
        .shadow(color: Color.black.opacity(shade), radius: blurRadius, x: lift.width, y: lift.height)
        .overlay(alignment: .top) {
            // Sticky notes are taped up. (Order tickets hang from a rail ball instead.)
            if look == .sticky {
                FlutteringTape(carrier: carrier, seed: PaperTone.seed(task.id), amount: peel, scale: 0.78)
            }
        }
        .modifier(HeldTurn(carrier: carrier, scale: scale))
        .scaleEffect(crumpling ? 0.1 : 1)
        .rotationEffect(.degrees(angle))
        .blur(radius: crumpling ? 2 : 0)
        .opacity(crumpling ? 0 : 1)
        .contentShape(Rectangle())
        // One click to write on it; press and drag to move it.
        .gesture(moveGesture(center: center).exclusively(before: TapGesture().onEnded { if !editing { onEdit() } }), including: mask)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
        .contextMenu { menu }
        .popover(isPresented: $pickingDue, arrowEdge: .bottom) { duePicker }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Task note: \(task.title)")
        .position(x: center.x + drag.width, y: center.y + drag.height)
        .zIndex(layer)
        .transition(.scale(scale: 0.6).combined(with: .opacity))
        // Done (or deleted): the tape comes off as the note crumples.
        .onChange(of: crumpling) { _, on in withAnimation(.easeIn(duration: 0.16)) { peel = on ? 1 : 0 } }
    }

    @ViewBuilder var menu: some View {
        Button("Edit") { onEdit() }
        Button(look == .sticky ? "Done (crumple)" : "Done (burn)") { onDone() }
        Button("Details") { onOpen() }
        Divider()
        Button(task.isUndated ? "Remind me…" : "Change reminder…") {
            dueDraft = task.isUndated ? Date().addingTimeInterval(3600) : task.due
            pickingDue = true
        }
        if !task.isUndated { Button("No due date") { onDue(nil) } }
        if look == .sticky {
            Menu("Color") {
                ForEach(BoardLayout.papers, id: \.self) { c in
                    Button(BoardLayout.paperName(c)) { onRecolor(c) }
                }
            }
        }
        Divider()
        Button("Take off the board (keep the task)") { onUnpin() }
        Button("Delete note and task", role: .destructive) { onDelete() }
    }

    var duePicker: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Remind me").font(.headline)
            DatePicker("Due", selection: $dueDraft, displayedComponents: [.date, .hourAndMinute])
                .datePickerStyle(.field)
            Text("It shows on your Tasks rail with this due date, and you get your usual reminders.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Cancel") { pickingDue = false }
                Button("Save") {
                    onDue(dueDraft)
                    pickingDue = false
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(Space.l)
        .frame(width: 280)
    }

    // MARK: Moving

    /// Press and drag: the tape peels back and the note lifts and swings from your pointer; let go and it's taped up
    /// where it is.
    func moveGesture(center: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named(Self.space))
            .onChanged { v in
                if !lifted {
                    Sounds.play(.peel)
                    let size = BoardLayout.note
                    carrier.grab(grip: CGPoint(x: min(max(v.startLocation.x - center.x + size.width / 2, 0), size.width),
                                               y: min(max(v.startLocation.y - center.y + size.height / 2, 0), size.height)))
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.72)) { lifted = true }
                    withAnimation(.easeOut(duration: 0.24)) { peel = TapeSpot.held }
                }
                drag = v.translation
                carrier.follow()
            }
            .onEnded { v in
                let dropped = CGPoint(x: center.x + v.translation.width, y: center.y + v.translation.height)
                onMove(BoardLayout.spot(spot, droppedAt: dropped, in: board))
                drag = .zero
                carrier.letGo()
                withAnimation(.spring(response: 0.26, dampingFraction: 0.7)) { lifted = false }
                withAnimation(.easeInOut(duration: 0.2)) { peel = 0 }
                runAfter(0.15) {
                    guard !lifted else { return }
                    Sounds.play(.stick)
                    withAnimation(.easeOut(duration: 0.08)) { pressed = true }
                    runAfter(0.09) { withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { pressed = false } }
                }
            }
    }
}
