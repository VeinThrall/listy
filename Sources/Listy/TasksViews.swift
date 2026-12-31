import SwiftUI

// MARK: - Rail, sticky notes, or both

/// The button at the top of the Tasks page: it shows how your tasks look now, and opens the pictures to pick another.
struct TasksViewPicker: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var notes: NotesStore
    @State private var open = false

    var body: some View {
        let now = store.config.paper
        Button { open.toggle() } label: { Label("How your tasks look", systemImage: now.symbol) }
            .instantName("How your tasks look")
            .accessibilityValue(now.short)
            .popover(isPresented: $open, arrowEdge: .bottom) {
                LookPicker(size: .compact)
                    .padding(Space.l)
                    .frame(width: 360)
                    .environmentObject(store)
                    .environmentObject(notes)
            }
            .onAppear {
                // Screenshots of the small picker.
                if Demo.isOn, CommandLine.arguments.contains("--demo-look-popover") { runAfter(1.2) { open = true } }
            }
    }
}

// MARK: - Tasks as sticky notes

/// A wall of sticky notes: one per task, soonest first. Done burns a note where it hangs.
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
    @EnvironmentObject var completions: CompletionStore
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        if horizontal {
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Space.l) { cards }
                .padding(.leading, Space.page)
                // (So the last one can be scrolled clear of the rail's spike.)
                .padding(.trailing, Space.page + RailRows.spike)
                .padding(.vertical, Space.m)
            }
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.column, maximum: 210), spacing: Space.l)], alignment: .leading, spacing: Space.l) { cards }
                    .padding(.horizontal, Space.page)
                    .padding(.top, Space.m)
                    .padding(.bottom, 84)
            }
        }
    }

    var cards: some View {
        ForEach(groups) { g in card(g) }
    }

    static let column: CGFloat = 176

    func card(_ g: DeadlineGroup) -> some View {
        let mine = DeskPick.mine(g, engine)
        return StickyTaskCard(group: g, station: Rail.station(g, stations), tilt: BoardLayout.tilts[PaperTone.seed(g.taskKey) % BoardLayout.tilts.count],
                              way: store.config.tapeWay, fired: completions.fired[g.taskKey] != nil, note: mine != nil ? mine?.note : completions.note(g),
                              now: now, cal: cal,
                              onDone: { onDone(g) }, onOpen: { onOpen(g) }, onFire: { onFire(g) },
                              onHold: { onHold(g) }, onVoid: { onVoid(g) },
                              startText: mine.map { BoardText.join(title: $0.title, note: $0.note) } ?? (completions.note(g) ?? ""),
                              writeHint: mine != nil ? "First line is the title" : "Your note on this task",
                              onWrite: { text in write(text, on: g) })
            // (By the time it's gone there's nothing left of it to see.)
            .transition(.opacity)
    }

    /// What you wrote on a note: your own task's title and note, or your note on a task from school.
    func write(_ text: String, on g: DeadlineGroup) {
        if var t = DeskPick.mine(g, engine) {
            let words = BoardText.words(text)
            guard !words.title.isEmpty else { return }
            t.title = words.title
            t.note = words.note
            engine.saveManual(t)
        } else if !DeskPick.isMine(g) {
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
    /// How notes' tape comes off.
    let way: TapeWay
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
    /// Done: it's burning (0 whole, 1 gone).
    @State private var burn: CGFloat = 0
    private var leaving: Bool { burn > 0 }
    @State private var editing = false
    @State private var text = ""
    /// What was on it when you started writing.
    @State private var wrote = ""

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
                // (If you peel your tape, its end lifts a little under your pointer.)
                NoteTape(seed: seed, lift: hovering && !editing ? way.hover : 0, way: way, scale: 0.88)
            }
            .modifier(BurnAway(progress: burn, seed: seed, slant: tilt < 0 ? -0.2 : 0.2))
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
            // (You went to another page, or Listy is closing: what you wrote is kept, and what burns is done.)
            .onDisappear(perform: save)
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                if leaving { onDone() } else { save() }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(group.title), \(undated ? "anytime" : Countdown.text(to: due, now: now))")
    }

    func begin() {
        guard !editing, !leaving else { return }
        text = startText
        wrote = startText
        withAnimation(.easeOut(duration: 0.15)) { editing = true }
    }

    func save() {
        guard editing else { return }
        withAnimation(.easeOut(duration: 0.15)) { editing = false }
        if text != wrote { onWrite(text) }
    }

    func finish() {
        guard !leaving else { return }
        if editing { save() }
        Sounds.play(.lighter)
        burn = 0.001
        runAfter(NoteFire.catches) {
            Sounds.play(.burn)
            withAnimation(.easeIn(duration: NoteFire.seconds)) { burn = 1 }
        }
        runAfter(NoteFire.all) { onDone() }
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
            Text("No courses yet. They show up here when your calendar names one.")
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
        .instantName(hidden.isEmpty ? "Courses" : "Courses, \(hidden.count) hidden")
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
