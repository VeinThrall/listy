import SwiftUI

// MARK: - Rail, sticky notes, or both

/// The switch at the top of the Tasks page.
struct TasksViewPicker: View {
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        Picker("View", selection: $store.config.tasksView) {
            ForEach(TasksView.allCases) { v in
                Label(v.title, systemImage: v.symbol).tag(v)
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
    @State private var pick: TasksView = .rail

    var body: some View {
        VStack(spacing: Space.l) {
            VStack(spacing: Space.xs) {
                Text("How should your tasks look?").font(.title2.weight(.semibold))
                Text("You can switch any time with the buttons at the top of this page.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: Space.m) {
                ForEach(TasksView.allCases) { v in
                    Button { pick = v } label: { card(v) }
                        .buttonStyle(.plain)
                }
            }
            Button("Use \(pick.title)") {
                Sounds.play(.serve)
                store.config.tasksView = pick
                store.config.tasksViewAsked = true
            }
            .buttonStyle(PillButtonStyle(prominent: true))
            .keyboardShortcut(.defaultAction)
        }
        .padding(Space.xl)
        .frame(maxWidth: 720)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Radius.l, style: .continuous))
        .shadow(color: Color.black.opacity(0.18), radius: 30, y: 12)
        .padding(Space.page)
        .onAppear { pick = store.config.tasksView }
    }

    func card(_ v: TasksView) -> some View {
        let chosen = pick == v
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

/// A wall of sticky notes: one per task, soonest first. Done crumples a note onto the spike.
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

    var body: some View {
        if horizontal {
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Space.l) {
                    ForEach(Array(groups.enumerated()), id: \.element.id) { i, g in card(g, index: i) }
                }
                .padding(.horizontal, Space.page)
                .padding(.vertical, Space.m)
            }
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 176, maximum: 210), spacing: Space.l)], alignment: .leading, spacing: Space.l) {
                    ForEach(Array(groups.enumerated()), id: \.element.id) { i, g in card(g, index: i) }
                }
                .padding(.horizontal, Space.page)
                .padding(.top, Space.m)
                .padding(.bottom, SpikeView.size.height + Space.l)
            }
        }
    }

    func card(_ g: DeadlineGroup, index i: Int) -> some View {
        StickyTaskCard(group: g, station: Rail.station(g, stations), tilt: BoardLayout.tilts[i % BoardLayout.tilts.count],
                       fired: completions.fired[g.taskKey] != nil, note: completions.note(g), now: now, cal: cal,
                       onDone: { onDone(g) }, onOpen: { onOpen(g) }, onFire: { onFire(g) },
                       onHold: { onHold(g) }, onVoid: { onVoid(g) })
            .transition(.scale(scale: 0.2, anchor: .bottomTrailing).combined(with: .opacity))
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

    @State private var hovering = false
    @State private var crumple = false

    var undated: Bool { group.lead.undated }
    var due: Date { group.due(cal: cal) }
    var late: Bool { !undated && due < now }
    var ink: Color { StationColor.isDark(station.color) ? Color.white : Color(hex: 0x2A2722) }

    var body: some View {
        let scale: CGFloat = crumple ? 0.1 : (hovering ? 1.03 : 1)
        let angle: Double = crumple ? tilt + 70 : (hovering ? tilt * 0.4 : tilt)
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Text((group.course ?? station.name).uppercased())
                    .font(.system(size: 9, weight: .bold))
                    .tracking(0.7)
                    .opacity(0.55)
                    .lineLimit(1)
                Spacer(minLength: 2)
                if fired {
                    Image(systemName: "flame.fill").font(.system(size: 10)).foregroundStyle(Theme.soon)
                        .help("Cooking")
                }
            }
            Text(group.title)
                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
            if let n = note, !n.isEmpty {
                Text(n).font(.system(size: 11, design: .rounded)).opacity(0.7).lineLimit(3)
            }
            Spacer(minLength: 0)
            HStack(alignment: .center) {
                Text(undated ? "Anytime" : Countdown.text(to: due, now: now))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(late ? Theme.late : ink.opacity(0.7))
                Spacer(minLength: 4)
                Button(action: finish) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.white)
                        .frame(width: 26, height: 26)
                        .background(Theme.accent, in: Circle())
                        .shadow(color: Color.black.opacity(0.18), radius: 2, y: 1)
                }
                .buttonStyle(.plain)
                .help("Done: crumple it onto the spike")
                .accessibilityLabel("Done: \(group.title)")
            }
        }
        .foregroundStyle(ink)
        .padding(EdgeInsets(top: 18, leading: 12, bottom: 10, trailing: 10))
        .frame(width: 184, height: 168, alignment: .topLeading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 3, style: .continuous).fill(station.paper)
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(LinearGradient(colors: [Color.clear, Color.black.opacity(0.07)], startPoint: .center, endPoint: .bottomTrailing))
            }
        )
        .overlay(alignment: .top) { Tape(lifted: hovering).offset(y: -9) }
        .shadow(color: Color.black.opacity(hovering ? 0.2 : 0.12), radius: hovering ? 10 : 3, y: hovering ? 8 : 2)
        .scaleEffect(scale)
        .rotationEffect(.degrees(angle))
        .opacity(crumple ? 0 : 1)
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: onOpen)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
        .contextMenu {
            Button("Done") { finish() }
            Button("Details") { onOpen() }
            Button(fired ? "Stop cooking" : "Start cooking") { onFire() }
            Divider()
            Button("Hold until tomorrow") { onHold() }
            Button("Void (not for me)") { onVoid() }
        }
        .padding(.top, 10)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(group.title), \(undated ? "anytime" : Countdown.text(to: due, now: now))")
    }

    func finish() {
        guard !crumple else { return }
        Sounds.play(.crumple)
        withAnimation(.easeIn(duration: 0.36)) { crumple = true }
        runAfter(0.38) { onDone() }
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
            Label(hidden.isEmpty ? "Courses" : "Courses (\(hidden.count) hidden)", systemImage: "books.vertical")
        }
        .fixedSize()
        .help("Choose which courses' tasks show up")
    }
}

/// Asked once when Listy finds courses it hasn't asked about (your first sync, or a new term).
struct CourseAskSheet: View {
    let courses: [CourseInfo]
    let done: () -> Void
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Label("Which courses should Listy show?", systemImage: "books.vertical")
                    .font(.title3.weight(.semibold))
                Text("Listy found these in AnimoSpace and your other accounts. Untick any you don't want on your list. You can change this any time in Tasks → Courses.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                CourseToggles(only: courses)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 320)
            HStack {
                Spacer()
                Button("Done") {
                    var known = Set(store.config.knownCourses)
                    for c in courses { known.insert(c.name) }
                    store.config.knownCourses = known.sorted()
                    done()
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(Space.xl)
        .frame(width: 460)
    }
}
