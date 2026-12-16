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
    static let papers: [UInt32] = [0xFFF1B8, 0xF9DCE1, 0xDCE8F7, 0xDCEFD9, 0xE7E1F7, 0xFBE1CC]
    static let tilts: [Double] = [-2.4, 1.8, -1.1, 2.6, -0.5, 1.2]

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

/// Sticky notes on the Today page. Each note is one of your tasks: it's on the Tasks rail too, and Done on
/// either one crumples the note and puts the ticket on the spike.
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
    @State private var finishedKey: String?
    @State private var finishedTitle = ""

    var body: some View {
        let shown = notes
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeading(title: "Sticky notes", symbol: "note.text") {
                if finishedKey != nil {
                    HStack(spacing: Space.s) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                        Text("“\(finishedTitle)” is on the spike").lineLimit(1).truncationMode(.middle)
                        Button("Undo", action: undoFinish)
                            .buttonStyle(.plain)
                            .foregroundStyle(Theme.ink)
                            .fontWeight(.semibold)
                    }
                    .font(.callout)
                    .transition(.opacity.combined(with: .move(edge: .trailing)))
                }
                Button(action: addNote) { Label("Note", systemImage: "plus") }
                    .buttonStyle(PillButtonStyle())
                    .help("New sticky note. It's added to your Tasks too.")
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
                            Text("Drag notes around. Double-click to edit. Done puts it on the spike.")
                                .font(.caption).foregroundStyle(.tertiary)
                        }
                        .frame(width: geo.size.width, height: geo.size.height)
                        .allowsHitTesting(false)
                    }
                    ForEach(shown) { t in note(t, board: geo.size) }
                    if let d = draft { note(d, board: geo.size) }
                }
            }
            .frame(height: BoardLayout.height)
        }
        .card()
        .animation(.easeOut(duration: 0.2), value: finishedKey)
    }

    func note(_ t: ManualTask, board: CGSize) -> some View {
        BoardNoteView(
            task: t, board: board, editing: editing == t.id, crumpling: crumpling.contains(t.id),
            dueText: dueText(t), text: $text,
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
            onOpen: { if let g = openGroup(for: t) { selection = g } },
            onUnpin: { engine.setBoardSpot(t.id, nil) },
            onDelete: { delete(t) }
        )
    }

    // MARK: Which notes

    /// Notes for tasks that aren't done yet.
    var notes: [ManualTask] {
        engine.manualTasks.filter { $0.board != nil && !isFinished($0) }
    }

    func groups(for t: ManualTask) -> [DeadlineGroup] {
        (engine.groups + engine.anytime).filter { g in
            g.entries.contains { $0.source == .manual && ManualTask.seriesID(of: $0.id) == t.id }
        }
    }

    func openGroup(for t: ManualTask) -> DeadlineGroup? {
        groups(for: t).first { !completions.isDone($0) }
    }

    func isFinished(_ t: ManualTask) -> Bool {
        let gs = groups(for: t)
        if gs.isEmpty { return completions.isDone(key: t.id) }
        return gs.allSatisfy { completions.isDone($0) }
    }

    func dueText(_ t: ManualTask) -> String? {
        guard !t.isUndated else { return nil }
        let fmt = Fmt(tz: store.timeZone)
        // Short enough to fit beside the Done button: "Thu 6:00 PM" this week, "Dec 28" later.
        let soon = t.due.timeIntervalSinceNow < 6 * 86_400
        let day = fmt.string(t.due, soon ? "EEE" : "MMM d")
        return t.allDay || !soon ? day : day + " " + fmt.time(t.due)
    }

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

    /// Done: the note crumples away and its ticket goes on the spike.
    func finish(_ t: ManualTask) {
        guard !crumpling.contains(t.id) else { return }
        if editing == t.id { commit() }
        Sounds.play(.crumple)
        withAnimation(.easeIn(duration: 0.38)) { _ = crumpling.insert(t.id) }
        runAfter(0.42) {
            let cal = store.calendar
            let g = openGroup(for: t)
                ?? DeadlineGroup(entries: [t.entry(stations: Stations.list(store.config), at: t.due, id: t.id)])
            if !completions.isDone(g) { completions.toggle(g, cal: cal) }
            crumpling.remove(t.id)
            let key = g.taskKey
            finishedKey = key
            finishedTitle = t.title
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

// MARK: - One note

struct BoardNoteView: View {
    let task: ManualTask
    let board: CGSize
    let editing: Bool
    let crumpling: Bool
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
    @FocusState private var focused: Bool

    var spot: BoardSpot { task.board ?? BoardSpot(x: 0.5, y: 0.5, paper: BoardLayout.papers[0], tilt: 0) }
    var ink: Color { StationColor.isDark(spot.paper) ? .white : Color(hex: 0x2A2722) }

    var body: some View {
        let center = BoardLayout.center(spot, in: board)
        let scale: CGFloat = crumpling ? 0.1 : (lifted ? 1.07 : (pressed ? 0.97 : 1))
        let angle: Double = crumpling ? spot.tilt + 70 : (lifted ? spot.tilt * 0.3 + 2 : spot.tilt)
        let shade: Double = lifted ? 0.26 : 0.13
        let blurRadius: CGFloat = lifted ? 18 : 3
        let lift: CGSize = lifted ? CGSize(width: 4, height: 16) : CGSize(width: 0, height: 2)
        let layer: Double = lifted ? 30 : (editing ? 20 : 0)
        let mask: GestureMask = editing ? .subviews : .all
        paper
            .frame(width: BoardLayout.note.width, height: BoardLayout.note.height)
            .overlay(alignment: .top) { Tape(lifted: lifted).offset(y: -9) }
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
                    .padding(6)
                    .help("Edit (or double-click the note)")
                    .transition(.opacity)
                }
            }
            .shadow(color: Color.black.opacity(shade), radius: blurRadius, x: lift.width, y: lift.height)
            .scaleEffect(scale)
            .rotationEffect(.degrees(angle))
            .blur(radius: crumpling ? 2 : 0)
            .opacity(crumpling ? 0 : 1)
            .contentShape(Rectangle())
            .gesture(moveGesture(center: center), including: mask)
            .onTapGesture(count: 2) { if !editing { onEdit() } }
            .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
            .contextMenu { menu }
            .popover(isPresented: $pickingDue, arrowEdge: .bottom) { duePicker }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Sticky note: \(task.title)")
            .position(x: center.x + drag.width, y: center.y + drag.height)
            .zIndex(layer)
            .transition(.scale(scale: 0.6).combined(with: .opacity))
    }

    // MARK: Paper and words

    var paper: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Color(hex: spot.paper))
            // A faint curl toward the bottom corner.
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(LinearGradient(colors: [.clear, .black.opacity(0.07)], startPoint: .center, endPoint: .bottomTrailing))
            if editing { editor } else { words }
        }
    }

    var words: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(task.title.isEmpty ? "New note" : task.title)
                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                .lineLimit(3)
            if let n = task.note, !n.isEmpty {
                Text(n)
                    .font(.system(size: 11.5, design: .rounded))
                    .opacity(0.72)
                    .lineLimit(4)
            }
            Spacer(minLength: 0)
            if let d = dueText {
                Label(d, systemImage: "bell")
                    .font(.system(size: 10.5, weight: .medium))
                    .opacity(0.65)
                    .lineLimit(1)
                    .padding(.trailing, 30)
            }
        }
        .foregroundStyle(ink)
        .padding(EdgeInsets(top: 16, leading: 12, bottom: 10, trailing: 12))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    var editor: some View {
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
            .padding(.bottom, 7)
        }
        .onAppear { runAfter(0.05) { focused = true } }
        .onChange(of: focused) { _, now in if !now { onSave() } }
        .onExitCommand(perform: onSave)
    }

    var doneButton: some View {
        Button(action: onDone) {
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(StationColor.isDark(spot.paper) ? Color(hex: 0x2A2722) : .white)
                .frame(width: 24, height: 24)
                .background(StationColor.isDark(spot.paper) ? Color.white : Theme.accent, in: Circle())
                .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
        }
        .buttonStyle(.plain)
        .opacity(hovering || lifted ? 1 : 0.55)
        .scaleEffect(hovering ? 1.06 : 1)
        .padding(8)
        .help("Done: crumple it and put it on the spike")
        .accessibilityLabel("Done")
    }

    @ViewBuilder var menu: some View {
        Button("Edit") { onEdit() }
        Button("Done") { onDone() }
        Button("Details") { onOpen() }
        Divider()
        Button(task.isUndated ? "Remind me…" : "Change reminder…") {
            dueDraft = task.isUndated ? Date().addingTimeInterval(3600) : task.due
            pickingDue = true
        }
        if !task.isUndated { Button("No due date") { onDue(nil) } }
        Menu("Color") {
            ForEach(BoardLayout.papers, id: \.self) { c in
                Button(paperName(c)) { onRecolor(c) }
            }
        }
        Divider()
        Button("Take off the board (keep the task)") { onUnpin() }
        Button("Delete note and task", role: .destructive) { onDelete() }
    }

    func paperName(_ c: UInt32) -> String {
        switch c {
        case 0xFFF1B8: return "Yellow"
        case 0xF9DCE1: return "Pink"
        case 0xDCE8F7: return "Blue"
        case 0xDCEFD9: return "Green"
        case 0xE7E1F7: return "Lilac"
        default: return "Peach"
        }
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

    /// Press and drag: the note peels off the board and lifts; let go and it sticks where it is.
    func moveGesture(center: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .onChanged { v in
                if !lifted {
                    Sounds.play(.peel)
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.68)) { lifted = true }
                }
                drag = v.translation
            }
            .onEnded { v in
                let dropped = CGPoint(x: center.x + v.translation.width, y: center.y + v.translation.height)
                onMove(BoardLayout.spot(spot, droppedAt: dropped, in: board))
                drag = .zero
                Sounds.play(.stick)
                withAnimation(.spring(response: 0.2, dampingFraction: 0.55)) {
                    lifted = false
                    pressed = true
                }
                runAfter(0.11) { withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { pressed = false } }
            }
    }
}

/// A strip of see-through tape holding the note. It lifts at one end while the note is moving.
struct Tape: View {
    let lifted: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
            .fill(Color.white.opacity(0.55))
            .overlay(RoundedRectangle(cornerRadius: 1.5, style: .continuous).strokeBorder(Color.black.opacity(0.05)))
            .frame(width: 54, height: 17)
            .rotationEffect(.degrees(lifted ? -9 : -3))
            .rotation3DEffect(.degrees(lifted ? 28 : 0), axis: (x: 1, y: 0, z: 0), anchor: .leading)
            .shadow(color: .black.opacity(lifted ? 0.12 : 0.05), radius: lifted ? 3 : 0.5, y: lifted ? 2 : 0.5)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
