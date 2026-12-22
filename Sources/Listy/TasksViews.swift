import SwiftUI

// MARK: - Rail, sticky notes, or both

/// The switch at the top of the Tasks page: a rail, sticky notes, or both.
struct TasksViewPicker: View {
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        Picker("View", selection: $store.config.tasksView) {
            ForEach(TasksView.allCases) { v in
                Image(systemName: v.symbol)
                    .accessibilityLabel(v.title)
                    .help(v.title)
                    .tag(v)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .help("Show your tasks as a rail of tickets, sticky notes, or both")
        .onChange(of: store.config.tasksView) { _, _ in Sounds.play(.toggleOn) }
    }
}

/// Asked the first time you open Tasks: how should your tasks look?
struct TasksViewChooser: View {
    @EnvironmentObject var store: ConfigStore
    @State private var pointed: TasksView?

    var body: some View {
        VStack(spacing: Space.l) {
            Text("How should your tasks look?").font(.title2.weight(.semibold))
            HStack(spacing: Space.m) {
                ForEach(TasksView.allCases) { v in
                    Button {
                        Sounds.play(.serve)
                        store.config.tasksView = v
                        store.config.tasksViewAsked = true
                    } label: { card(v) }
                        .buttonStyle(.plain)
                        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { pointed = h ? v : nil } }
                }
            }
        }
        .padding(Space.xl)
        .frame(maxWidth: 720)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Radius.l, style: .continuous))
        .shadow(color: Color.black.opacity(0.18), radius: 30, y: 12)
        .padding(Space.page)
    }

    func card(_ v: TasksView) -> some View {
        let chosen = pointed == v
        return VStack(alignment: .leading, spacing: Space.s) {
            ChooserSketch(view: v)
                .frame(height: 96)
                .frame(maxWidth: .infinity)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
            Label(v.title, systemImage: v.symbol).font(.headline)
            Text(v.detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.m)
        .frame(width: 200, alignment: .topLeading)
        .frame(minHeight: 200, alignment: .topLeading)
        .background(Color.primary.opacity(chosen ? 0.06 : 0.02), in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.m, style: .continuous)
            .strokeBorder(chosen ? Theme.accent : Theme.hairline, lineWidth: chosen ? 2 : 1))
        .contentShape(Rectangle())
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// A tiny drawing of each choice.
struct ChooserSketch: View {
    let view: TasksView

    var body: some View {
        switch view {
        case .rail: rail
        case .notes: notes
        case .both: VStack(spacing: 6) { rail.frame(height: 44); notes.frame(height: 40) }
        }
    }

    var rail: some View {
        VStack(spacing: 4) {
            Capsule().fill(Color.gray.opacity(0.5)).frame(height: 3)
            HStack(alignment: .top, spacing: 6) {
                ForEach(0..<4, id: \.self) { i in
                    TicketShape(tooth: 3)
                        .fill(Color(hex: [0xDCEFD9, 0xF9DCE1, 0xDCE8F7, 0xFBE1CC][i]))
                        .frame(width: 26, height: i % 2 == 0 ? 40 : 32)
                }
            }
        }
        .padding(8)
    }

    var notes: some View {
        HStack(spacing: 8) {
            ForEach(0..<4, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color(hex: BoardLayout.papers[i]))
                    .frame(width: 28, height: 26)
                    .rotationEffect(.degrees(BoardLayout.tilts[i] * 2))
                    .shadow(color: Color.black.opacity(0.12), radius: 1, y: 1)
            }
        }
        .padding(8)
    }
}

// MARK: - Tasks as sticky notes

/// A wall of sticky notes: one per task, soonest first. Done takes a note's tape off, and it flies to the spike.
struct StickyWall: View {
    let groups: [DeadlineGroup]
    let stations: [StationDef]
    let now: Date
    let cal: Calendar
    let onDone: (DeadlineGroup) -> Void
    let onOpen: (DeadlineGroup) -> Void
    let onFire: (DeadlineGroup) -> Void
    let onHold: (DeadlineGroup) -> Void
    let onVoid: (DeadlineGroup) -> Void
    var horizontal = false
    let moves: RailMoves
    @EnvironmentObject var completions: CompletionStore
    @EnvironmentObject var engine: SyncEngine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if horizontal {
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Space.l) { cards }
                .padding(.leading, Space.page)
                // (So the last one can be scrolled clear of the spike.)
                .padding(.trailing, Space.page + RailRows.spike)
                .padding(.vertical, Space.m)
            }
        } else {
            GeometryReader { geo in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.column, maximum: 210), spacing: Space.l)], alignment: .leading, spacing: Space.l) { cards }
                    .padding(.horizontal, Space.page)
                    // Clear of the spike, unless that would cost a whole column of notes.
                    .padding(.trailing, Self.columns(geo.size.width - RailRows.spike) == Self.columns(geo.size.width) ? RailRows.spike : 0)
                    .padding(.top, Space.m)
                    .padding(.bottom, SpikeView.size.height + Space.l)
                }
            }
        }
    }

    /// (On its way to the spike, a note passes in front of the ones after it.)
    var cards: some View {
        ForEach(Array(groups.enumerated()), id: \.element.id) { i, g in
            card(g).zIndex(Double(groups.count - i))
        }
    }

    static let column: CGFloat = 176

    /// How many notes fit side by side.
    static func columns(_ width: CGFloat) -> Int {
        Int(((width - Space.page * 2 + Space.l) / (column + Space.l)).rounded(.down))
    }

    func card(_ g: DeadlineGroup) -> some View {
        let mine = engine.manualTask(for: g)
        return StickyTaskCard(group: g, station: Rail.station(g, stations), tilt: BoardLayout.tilts[PaperTone.seed(g.taskKey) % BoardLayout.tilts.count],
                              fired: completions.fired[g.taskKey] != nil, note: mine != nil ? mine?.note : completions.note(g),
                              now: now, cal: cal,
                              onDone: { onDone(g) }, onOpen: { onOpen(g) }, onFire: { onFire(g) },
                              onHold: { onHold(g) }, onVoid: { onVoid(g) },
                              startText: mine.map { BoardText.join(title: $0.title, note: $0.note) } ?? (completions.note(g) ?? ""),
                              writeHint: mine != nil ? "First line is the title" : "Your note on this task",
                              onWrite: { text in write(text, on: g) })
            // (In the strip under the rail there's little room to swing up.)
            .transition(PaperMove(key: g.taskKey, moves: moves, completions: completions, hop: horizontal ? 8 : 54, calm: reduceMotion))
    }

    /// What you wrote on a note: your own task's title and note, or your note on a task from school.
    func write(_ text: String, on g: DeadlineGroup) {
        if var t = engine.manualTask(for: g) {
            let words = BoardText.words(text)
            guard !words.title.isEmpty else { return }
            t.title = words.title
            t.note = words.note
            engine.saveManual(t)
        } else {
            let n = text.trimmingCharacters(in: .whitespacesAndNewlines)
            completions.setNote(g, n.isEmpty ? nil : n)
        }
    }
}

/// One task as a sticky note, in its station's color.
struct StickyTaskCard: View {
    let group: DeadlineGroup
    let station: StationDef
    let tilt: Double
    let fired: Bool
    let note: String?
    let now: Date
    let cal: Calendar
    let onDone: () -> Void
    let onOpen: () -> Void
    let onFire: () -> Void
    let onHold: () -> Void
    let onVoid: () -> Void
    /// What you're writing starts as this (your task's title and note, or your note on a school task)…
    var startText: String = ""
    var writeHint: String = "Your note on this task"
    /// …and is kept with this.
    var onWrite: (String) -> Void = { _ in }

    @State private var hovering = false
    /// Done: its tape is coming off, and it's about to fly to the spike.
    @State private var leaving = false
    /// How far its tape is peeled (all the way when it's done).
    @State private var peel: CGFloat = 0
    @State private var editing = false
    @State private var text = ""

    var undated: Bool { group.lead.undated }
    var due: Date { group.due(cal: cal) }
    var late: Bool { !undated && due < now }
    var ink: Color { StationColor.isDark(station.color) ? Color.white : Color(hex: 0x2A2722) }

    var body: some View {
        let scale: CGFloat = hovering ? 1.03 : 1
        let angle: Double = hovering ? tilt * 0.4 : tilt
        let urgent: Bool = !undated && due.timeIntervalSince(now) < 86_400
        let paper: UInt32 = PostIt.paper(for: station.color)
        let seed: Int = PaperTone.seed(group.taskKey)
        StickyFace(paper: paper, header: group.course ?? (DeskPick.isMine(group) ? nil : station.name), title: group.title, note: note,
                   due: undated ? "Anytime" : Countdown.text(to: due, now: now), dueUrgent: urgent, cooking: fired,
                   lifted: hovering && !editing, editing: editing, text: $text, editHint: writeHint,
                   onSave: save, titleWhileWriting: !DeskPick.isMine(group), onDone: finish)
            .frame(width: 184, height: 176)
            .overlay(alignment: .top) {
                // The tape's end lifts a little under your pointer, and comes off when it's done.
                NoteTape(seed: seed, amount: max(peel, hovering && !editing ? 0.17 : 0), scale: 0.88)
            }
            .scaleEffect(editing ? 1 : scale)
            .rotationEffect(.degrees(editing ? tilt * 0.3 : angle))
            .contentShape(Rectangle())
            // One click to write on it.
            .gesture(TapGesture().onEnded { begin() }, including: editing ? .subviews : .all)
            .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
            .contextMenu {
                Button { finish() } label: { Label("Done", systemImage: "checkmark") }
                Button { begin() } label: { Label("Edit", systemImage: "pencil") }
                Button { onFire() } label: { Label(fired ? "Stop cooking" : "Start cooking", systemImage: "frying.pan") }
                Button { onHold() } label: { Label("Hold until tomorrow", systemImage: "pause") }
                Button { onOpen() } label: { Label("Details", systemImage: "info.circle") }
                Divider()
                Button { onVoid() } label: { Label("Not for me", systemImage: "eye.slash") }
            }
            .padding(.top, 14)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(group.title), \(undated ? "anytime" : Countdown.text(to: due, now: now))")
    }

    func begin() {
        guard !editing, !leaving else { return }
        text = startText
        withAnimation(.easeOut(duration: 0.15)) { editing = true }
    }

    func save() {
        guard editing else { return }
        withAnimation(.easeOut(duration: 0.15)) { editing = false }
        if text != startText { onWrite(text) }
    }

    func finish() {
        guard !leaving else { return }
        if editing { save() }
        leaving = true
        Sounds.play(.peel)
        withAnimation(.easeIn(duration: 0.18)) { peel = 1 }
        runAfter(0.16) { onDone() }
    }
}

// MARK: - Which courses

/// Courses you can show or hide. Hidden courses' tasks leave the rail, Today, the widgets and reminders.
struct CourseToggles: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    var only: [CourseInfo]? = nil

    var body: some View {
        let list = only ?? engine.courses
        if list.isEmpty {
            Text("No courses yet. They show up here after Listy reads AnimoSpace.")
                .font(.callout)
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: Space.s) {
                ForEach(list) { c in
                    Toggle(isOn: shown(c.name)) {
                        HStack(spacing: Space.s) {
                            Text(c.name).font(.body.weight(.medium))
                            Text("\(c.count) · \(c.from)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .toggleStyle(.checkbox)
                }
            }
        }
    }

    func shown(_ name: String) -> Binding<Bool> {
        Binding(
            get: { !store.config.hiddenCourses.contains(name) },
            set: { on in
                var hidden = Set(store.config.hiddenCourses)
                if on { hidden.remove(name) } else { hidden.insert(name) }
                store.config.hiddenCourses = hidden.sorted()
                Sounds.play(on ? .toggleOn : .toggleOff)
            }
        )
    }
}

/// The Courses menu at the top of the Tasks page.
struct CoursesMenu: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        let hidden = Set(store.config.hiddenCourses)
        Menu {
            if engine.courses.isEmpty {
                Text("No courses found yet")
            } else {
                Button("Show all courses") { store.config.hiddenCourses = [] }
                Divider()
                ForEach(engine.courses) { c in
                    Toggle(c.name, isOn: Binding(
                        get: { !hidden.contains(c.name) },
                        set: { on in
                            var h = hidden
                            if on { h.remove(c.name) } else { h.insert(c.name) }
                            store.config.hiddenCourses = h.sorted()
                        }
                    ))
                }
            }
        } label: {
            Label("Courses", systemImage: hidden.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        }
        .fixedSize()
        .help(hidden.isEmpty ? "Choose which courses show" : "\(hidden.count) of your courses hidden")
    }
}

/// Asked once when Listy finds courses it hasn't asked about (your first sync, or a new term).
struct CourseAskSheet: View {
    let courses: [CourseInfo]
    let done: () -> Void
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            HStack(alignment: .top) {
                Text("Which courses should Listy show?")
                    .font(.title3.weight(.semibold))
                Spacer()
                SheetButtons(save: "Done", onSave: {
                    var known = Set(store.config.knownCourses)
                    for c in courses { known.insert(c.name) }
                    store.config.knownCourses = known.sorted()
                    done()
                })
            }
            ScrollView {
                CourseToggles(only: courses)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 320)
        }
        .padding(Space.xl)
        .frame(width: 420)
    }
}
