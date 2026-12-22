import SwiftUI

/// The home page: what's next, what's due today, things with no due date, your week, and quizzes coming up.
struct TodayView: View {
    @Binding var page: Page
    @Binding var selection: DeadlineGroup?
    @Binding var taskList: TaskListKind?
    @EnvironmentObject var kitchen: Kitchen
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var session: CanvasSession
    @AppStorage("prepSelection") private var prepSelection: String = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                header
                QuickAddBar()
                if nothingSetUp { setupCard }
                TodayBoard(selection: $selection)
                HStack(alignment: .top, spacing: Space.l) {
                    // (Only cards with something in them.)
                    VStack(spacing: Space.l) {
                        NextUpCard(selection: $selection)
                        if !kitchen.today.isEmpty || !kitchen.tomorrow.isEmpty || !kitchen.missed.isEmpty { todayCard }
                        if !kitchen.anytime.isEmpty || needsSignIn { anytimeCard }
                    }
                    .frame(maxWidth: .infinity)
                    VStack(spacing: Space.l) {
                        WeekCard(taskList: $taskList)
                        if !kitchen.exams.isEmpty { examsCard }
                    }
                    .frame(width: 340)
                }
            }
            .padding(Space.page)
            .frame(maxWidth: 1120, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    var nothingSetUp: Bool {
        let c = store.config
        return !c.canvasEnabled && !c.classroomEnabled && !c.gmailEnabled && !c.googleCalendarEnabled && !c.appleEnabled
            && engine.manualTasks.isEmpty && !engine.demo
    }

    var needsSignIn: Bool { store.config.canvasEnabled && session.needsSignIn && !engine.demo }

    var greeting: String {
        let h = store.calendar.component(.hour, from: Date())
        if h < 12 { return "Good morning" }
        if h < 18 { return "Good afternoon" }
        return "Good evening"
    }

    var header: some View {
        let fmt = Fmt(tz: store.timeZone)
        let name = session.displayName.map { ", " + ($0.components(separatedBy: " ").first ?? $0) } ?? ""
        return PageHeader(greeting + name, subtitle: fmt.string(Date(), "EEEE, MMMM d"))
    }

    var setupCard: some View {
        HStack(spacing: Space.l) {
            Image(systemName: "graduationcap.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("Connect your school").font(.cardTitle)
                Text("About a minute.").font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Connect") { page = .connections }
                .buttonStyle(PillButtonStyle(prominent: true))
        }
        .card()
    }

    var todayCard: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeading(title: "Today", symbol: "sun.max") {
                if !kitchen.missed.isEmpty {
                    Button { taskList = .missing } label: {
                        Label("\(kitchen.missed.count)", systemImage: "exclamationmark.circle.fill")
                    }
                    .buttonStyle(PillButtonStyle(tint: Theme.late))
                    .help("\(kitchen.missed.count) missed: see them")
                    .accessibilityLabel("\(kitchen.missed.count) missed")
                }
            }
            if kitchen.today.isEmpty {
                Text("Nothing due today.").font(.callout).foregroundStyle(.secondary).padding(.vertical, Space.xs)
            }
            ForEach(kitchen.today.prefix(6)) { g in TaskRow(group: g) { selection = g } }
            if !kitchen.tomorrow.isEmpty {
                Text("Tomorrow").font(.caption.weight(.medium)).foregroundStyle(.secondary).padding(.top, Space.s)
                ForEach(kitchen.tomorrow.prefix(4)) { g in TaskRow(group: g) { selection = g } }
            }
        }
        .card()
    }

    var examsCard: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeading("Quizzes & exams", symbol: "graduationcap")
            ForEach(kitchen.exams.prefix(4)) { g in
                ExamRow(group: g) {
                    prepSelection = g.taskKey
                    page = .prep
                }
            }
        }
        .card()
    }

    var anytimeCard: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeading(title: "No due date", symbol: "infinity") {
                if kitchen.anytime.count > 4 {
                    Button { page = .orders } label: {
                        HStack(spacing: 2) {
                            Text("\(kitchen.anytime.count)").monospacedDigit()
                            Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .help("See all \(kitchen.anytime.count)")
                }
            }
            if kitchen.anytime.isEmpty {
                HStack {
                    Text("Sign in to AnimoSpace to see these.").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Sign in") { session.showingSignIn = true }.buttonStyle(PillButtonStyle())
                }
            }
            ForEach(kitchen.anytime.prefix(4)) { g in TaskRow(group: g) { selection = g } }
        }
        .card()
    }
}

/// Type a task the way you'd say it, press Return, and it's on the rail.
struct QuickAddBar: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @State private var text = ""
    @State private var added: String?
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: "plus")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(focused ? Theme.ink : Color.secondary)
            TextField("FDNACCT quiz fri 3pm", text: $text)
                .accessibilityLabel("Add a task")
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .focused($focused)
                .onSubmit(add)
            if let added {
                Label(added, systemImage: "checkmark")
                    .font(.caption)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, Space.l)
        .frame(height: 44)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Radius.m + 2, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.m + 2, style: .continuous)
            .strokeBorder(focused ? Theme.accent.opacity(0.55) : Theme.hairline, lineWidth: focused ? 1.5 : 0.75))
        .animation(.easeOut(duration: 0.15), value: added)
        .animation(.easeOut(duration: 0.15), value: focused)
    }

    func add() {
        let raw = text.trimmingCharacters(in: .whitespaces)
        guard !raw.isEmpty else { return }
        let cal = store.calendar
        let split = QuickAdd.splitUndated(raw)
        let undated = split.undated
        let cleaned = split.text
        let courses = Array(Set(engine.groups.compactMap { $0.course })).sorted()
        let p = QuickAdd.parse(cleaned, now: Date(), cal: cal, stations: Stations.list(store.config), courses: courses)
        var t = ManualTask(due: p.due)
        t.title = p.title.isEmpty ? cleaned : p.title
        t.course = p.course
        t.stationID = p.stationID
        if let n = p.stationName { t.kind = n }
        t.repeatRule = undated ? nil : p.repeatRule
        if undated { t.noDueDate = true }
        engine.saveManual(t)
        NotificationCenter.default.post(name: .animoTaskAdded, object: nil, userInfo: ["title": t.title, "id": t.id])
        let fmt = Fmt(tz: store.timeZone)
        added = undated ? "No due date" : fmt.string(t.due, "EEE MMM d, h:mm a")
        text = ""
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            added = nil
        }
    }
}

/// The next thing due, big.
struct NextUpCard: View {
    @Binding var selection: DeadlineGroup?
    @EnvironmentObject var kitchen: Kitchen
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var completions: CompletionStore
    @EnvironmentObject var cook: CookTimer

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if let g = kitchen.next {
                let cal = store.calendar
                let due = g.due(cal: cal)
                let st = Rail.station(g, Stations.list(store.config))
                SectionHeading(title: "Up next", symbol: "arrow.forward.circle") {
                    IconButton(symbol: "timer", name: "Focus on this", size: 34) { cook.open(for: g) }
                    IconButton(symbol: "checkmark", name: "Done", prominent: true, size: 34) { completions.toggle(g, cal: cal) }
                }
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(metaLine(g.course, st.name))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                    Button { selection = g } label: {
                        Text(g.title)
                            .font(.system(size: 22, weight: .semibold))
                            .multilineTextAlignment(.leading)
                            .lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .buttonStyle(.plain)
                    .help("Details")
                    HStack(spacing: Space.s) {
                        Text(Fmt(tz: store.timeZone).string(g.start, g.allDay ? "EEEE, MMM d" : "EEEE 'at' h:mm a"))
                            .foregroundStyle(.secondary)
                        Text("·").foregroundStyle(.tertiary)
                        Text(Countdown.text(to: due)).foregroundStyle(Countdown.color(to: due))
                    }
                    .font(.callout)
                }
            } else {
                EmptyState(symbol: "checkmark.seal", title: "All clear", message: "Nothing else is due.")
            }
        }
        .card(padding: Space.xl)
    }
}

/// This week's progress as a ring, with served, to do and missed.
struct WeekCard: View {
    @Binding var taskList: TaskListKind?
    @EnvironmentObject var kitchen: Kitchen
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        let o = kitchen.overview
        let total = max(o.total, 1)
        let share = Double(o.completed.count) / Double(total)
        return VStack(alignment: .leading, spacing: Space.l) {
            // The title is the switch: click it for the week, two weeks or the term.
            Menu {
                Picker("Count", selection: $store.config.overviewRange) {
                    ForEach(OverviewRange.allCases) { r in Text(r.title).tag(r) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                HStack(spacing: Space.s) {
                    Image(systemName: "chart.pie").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                    Text(store.config.overviewRange.title).font(.cardTitle)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.tertiary)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .help("Change how far ahead this counts")
            HStack(spacing: Space.xl) {
                ZStack {
                    Circle().stroke(Theme.fill, lineWidth: 9)
                    Circle()
                        .trim(from: 0, to: CGFloat(share))
                        .stroke(Theme.accent, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeOut(duration: 0.5), value: share)
                    Text("\(Int((share * 100).rounded()))%").font(.system(size: 19, weight: .semibold, design: .rounded))
                }
                .frame(width: 84, height: 84)
                VStack(alignment: .leading, spacing: Space.s) {
                    stat("Done", o.completed.count, Theme.accent) { taskList = .completed }
                    stat("To do", o.pending.count, Theme.second) { taskList = .pending }
                    stat("Missed", o.missing.count, Theme.late) { taskList = .missing }
                }
            }
        }
        .card()
    }

    func stat(_ label: String, _ n: Int, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.s) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(label).font(.callout).foregroundStyle(.secondary)
                Spacer(minLength: Space.xs)
                Text("\(n)").font(.system(size: 14, weight: .semibold).monospacedDigit())
            }
            .frame(width: 120)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Show \(label.lowercased()) tasks")
    }
}

/// A quiz or exam with its countdown; click it for its prep pack.
struct ExamRow: View {
    let group: DeadlineGroup
    let openPrep: () -> Void
    @EnvironmentObject var store: ConfigStore
    @State private var hovering = false

    var body: some View {
        let cal = store.calendar
        let days = max(0, cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: group.start)).day ?? 0)
        Button(action: openPrep) {
            HStack(spacing: Space.m) {
                VStack(spacing: -1) {
                    Text("\(days)").font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(days <= 3 ? Countdown.color(to: group.start) : Color.primary)
                    Text(days == 1 ? "day" : "days").font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary)
                }
                .frame(width: 42, height: 42)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(group.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Text(metaLine(group.course, Fmt(tz: store.timeZone).string(group.start, "EEE MMM d")))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: Space.s)
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
            }
            .padding(Space.xs)
            .background(hovering ? Theme.fill : Color.clear, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Open its prep pack")
    }
}
