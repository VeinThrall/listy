import SwiftUI

/// The home page: what's next, what's due today, exams coming up, things with no due date, and the latest news.
struct TodayView: View {
    @Binding var page: Page
    @Binding var selection: DeadlineGroup?
    @Binding var taskList: TaskListKind?
    let newTask: () -> Void
    @EnvironmentObject var kitchen: Kitchen
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var session: CanvasSession
    @EnvironmentObject var library: LibraryStore
    @AppStorage("prepSelection") private var prepSelection: String = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                header
                QuickAddBar(more: newTask)
                if nothingSetUp { setupCard }
                HStack(alignment: .top, spacing: Space.l) {
                    VStack(spacing: Space.l) {
                        NextUpCard(selection: $selection)
                        todayCard
                        anytimeCard
                    }
                    VStack(spacing: Space.l) {
                        WeekCard(taskList: $taskList)
                        examsCard
                        newsCard
                    }
                }
            }
            .padding(Space.page)
            .frame(maxWidth: 1180, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    var nothingSetUp: Bool {
        let c = store.config
        return !c.canvasEnabled && !c.classroomEnabled && !c.gmailEnabled && !c.googleCalendarEnabled && !c.appleEnabled
            && engine.manualTasks.isEmpty && !engine.demo
    }

    var greeting: String {
        let h = store.calendar.component(.hour, from: Date())
        if h < 12 { return "Good morning" }
        if h < 18 { return "Good afternoon" }
        return "Good evening"
    }

    var header: some View {
        let fmt = Fmt(tz: store.timeZone)
        let name = session.displayName.map { ", " + ($0.components(separatedBy: " ").first ?? $0) } ?? ""
        return PageHeader(greeting + name, subtitle: fmt.string(Date(), "EEEE, MMMM d") + " · " + summaryLine)
    }

    var summaryLine: String {
        let n = kitchen.today.count
        if !kitchen.missed.isEmpty { return "\(n) due today, \(kitchen.missed.count) missed" }
        if n == 0 { return "nothing due today" }
        return n == 1 ? "1 thing due today" : "\(n) things due today"
    }

    var setupCard: some View {
        HStack(spacing: Space.l) {
            Image(systemName: "graduationcap.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(Theme.green, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Connect your school").font(.cardTitle)
                Text("Sign in to AnimoSpace and allow your calendars. It takes about a minute.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Open Connections") { page = .connections }
                .buttonStyle(PillButtonStyle(prominent: true))
        }
        .card()
    }

    var todayCard: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeading(title: "Today", symbol: "sun.max") {
                if !kitchen.missed.isEmpty {
                    Button("\(kitchen.missed.count) missed") { taskList = .missing }
                        .buttonStyle(PillButtonStyle(tint: Theme.red))
                }
            }
            if kitchen.today.isEmpty {
                Text("Nothing due today.").font(.callout).foregroundStyle(.secondary)
            }
            ForEach(kitchen.today.prefix(6)) { g in TaskRow(group: g) { selection = g } }
            if !kitchen.tomorrow.isEmpty {
                Text("Tomorrow").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, Space.xs)
                ForEach(kitchen.tomorrow.prefix(4)) { g in TaskRow(group: g) { selection = g } }
            }
        }
        .card()
    }

    var examsCard: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeading(title: "Quizzes & exams", symbol: "graduationcap") {
                Button("Exam Prep") { page = .prep }
                    .buttonStyle(PillButtonStyle())
            }
            if kitchen.exams.isEmpty {
                Text("No quizzes or exams in the next six weeks.").font(.callout).foregroundStyle(.secondary)
            }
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
        VStack(alignment: .leading, spacing: Space.m) {
            SectionHeading(title: "No due date", symbol: "infinity") {
                if !kitchen.anytime.isEmpty { Chip(text: "\(kitchen.anytime.count)", color: Theme.purple) }
            }
            if kitchen.anytime.isEmpty {
                if store.config.canvasEnabled && !session.isSignedIn && !engine.demo {
                    hint("Sign in to AnimoSpace to see activities that have no due date.", button: "Sign in") {
                        session.showingSignIn = true
                    }
                } else {
                    Text("Nothing open without a date.").font(.callout).foregroundStyle(.secondary)
                }
            }
            ForEach(kitchen.anytime.prefix(6)) { g in TaskRow(group: g) { selection = g } }
            if kitchen.anytime.count > 6 {
                Button("See all \(kitchen.anytime.count) on the Orders page") { page = .orders }
                    .buttonStyle(.link)
                    .font(.callout)
            }
        }
        .card()
    }

    var newsCard: some View {
        let fmt = Fmt(tz: store.timeZone)
        let news = Array(library.allNews.prefix(4))
        return VStack(alignment: .leading, spacing: Space.m) {
            SectionHeading("Latest from AnimoSpace", symbol: "megaphone")
            if news.isEmpty {
                if store.config.canvasEnabled && !session.isSignedIn && !engine.demo {
                    hint("Sign in to AnimoSpace to see your course announcements here.", button: "Sign in") {
                        session.showingSignIn = true
                    }
                } else {
                    Text("No announcements yet.").font(.callout).foregroundStyle(.secondary)
                }
            }
            ForEach(news) { n in
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack(spacing: Space.s) {
                        if let c = n.course { Chip(text: c, color: Theme.blue) }
                        if let d = n.posted { Text(fmt.string(d, "MMM d")).font(.caption).foregroundStyle(.secondary) }
                        Spacer(minLength: 0)
                        if let u = safeLink(n.url) {
                            Link(destination: u) { Image(systemName: "arrow.up.right.square") }
                                .help("Open in AnimoSpace")
                        }
                    }
                    Text(n.title).font(.rounded(14, .semibold)).lineLimit(2)
                    Text(n.text).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                }
                .padding(.vertical, Space.xxs)
                if n.id != news.last?.id { Divider() }
            }
        }
        .card()
    }

    func hint(_ text: String, button: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: Space.m) {
            Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.s)
            Button(button, action: action).buttonStyle(PillButtonStyle(prominent: true))
        }
    }
}

/// Type a task the way you'd say it, press Return, and it's on the rail.
struct QuickAddBar: View {
    let more: () -> Void
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @State private var text = ""
    @State private var added: String?
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: "plus.circle.fill")
                .font(.system(size: 18))
                .foregroundStyle(Theme.green)
            TextField("Add a task, like “FDNACCT quiz fri 3pm” or “Read chapter 4, no due date”", text: $text)
                .textFieldStyle(.plain)
                .font(.rounded(15))
                .focused($focused)
                .onSubmit(add)
            if let added {
                Text(added).font(.caption).foregroundStyle(Theme.green).lineLimit(1).transition(.opacity)
            }
            Button("More…", action: more)
                .buttonStyle(PillButtonStyle())
                .help("Open the full New task form")
        }
        .padding(.horizontal, Space.l)
        .frame(height: 48)
        .background(.background, in: RoundedRectangle(cornerRadius: Radius.l, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.l, style: .continuous)
            .strokeBorder(focused ? Theme.green.opacity(0.6) : Color.primary.opacity(0.08), lineWidth: focused ? 2 : 1))
        .animation(.easeOut(duration: 0.15), value: added)
    }

    func add() {
        let raw = text.trimmingCharacters(in: .whitespaces)
        guard !raw.isEmpty else { return }
        let cal = store.calendar
        let lower = raw.lowercased()
        let undated = lower.contains("no due date") || lower.contains("no deadline") || lower.contains("anytime")
        var cleaned = raw
        for phrase in ["no due date", "no deadline", "anytime"] {
            cleaned = cleaned.replacingOccurrences(of: phrase, with: "", options: .caseInsensitive)
        }
        cleaned = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: " ,-–"))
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
        added = undated ? "Added “\(t.title)” · no due date" : "Added “\(t.title)” · \(fmt.string(t.due, "EEE MMM d, h:mm a"))"
        text = ""
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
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
            SectionHeading("Up next", symbol: "arrow.right.circle")
            if let g = kitchen.next {
                let cal = store.calendar
                let due = g.due(cal: cal)
                let st = Rail.station(g, Stations.list(store.config))
                HStack(spacing: Space.s) {
                    Chip(text: st.name, color: st.ink)
                    if let c = g.course { Chip(text: c, color: Theme.blue) }
                    Spacer()
                    Chip(text: Countdown.text(to: due), color: Countdown.color(to: due), symbol: "clock")
                }
                Text(g.title)
                    .font(.rounded(22, .bold))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Due " + Fmt(tz: store.timeZone).string(g.start, g.allDay ? "EEEE, MMM d" : "EEEE, MMM d 'at' h:mm a"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                HStack(spacing: Space.s) {
                    Button { cook.open(for: g) } label: { Label("Get cooking", systemImage: "flame") }
                        .buttonStyle(PillButtonStyle(prominent: true, tint: Theme.orange))
                    Button { completions.toggle(g, cal: cal) } label: { Label("Serve", systemImage: "checkmark") }
                        .buttonStyle(PillButtonStyle(prominent: true))
                    Button("Details") { selection = g }
                        .buttonStyle(PillButtonStyle())
                }
                .padding(.top, Space.xs)
            } else {
                EmptyState(symbol: "sparkles", title: "Kitchen's clear", message: "Nothing else is due. Enjoy the break, or add a task above.")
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
        return VStack(alignment: .leading, spacing: Space.m) {
            SectionHeading(title: store.config.overviewRange.title, symbol: "chart.pie") {
                Picker("Range", selection: $store.config.overviewRange) {
                    ForEach(OverviewRange.allCases) { r in Text(r.short).tag(r) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 180)
            }
            HStack(spacing: Space.xl) {
                ZStack {
                    Circle().stroke(Theme.green.opacity(0.12), lineWidth: 10)
                    Circle()
                        .trim(from: 0, to: CGFloat(o.completed.count) / CGFloat(total))
                        .stroke(Theme.green, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text("\(Int((Double(o.completed.count) / Double(total) * 100).rounded()))%").font(.rounded(20, .bold))
                        Text("done").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 92, height: 92)
                VStack(alignment: .leading, spacing: Space.s) {
                    stat("Served", o.completed.count, Theme.green) { taskList = .completed }
                    stat("To do", o.pending.count, Theme.blue) { taskList = .pending }
                    stat("Missed", o.missing.count, Theme.red) { taskList = .missing }
                }
            }
        }
        .card()
    }

    func stat(_ label: String, _ n: Int, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.s) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(label).font(.callout)
                Text("\(n)").font(.rounded(15, .bold)).foregroundStyle(color)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Show \(label.lowercased()) tasks")
    }
}

/// A quiz or exam with its countdown and a way into its prep pack.
struct ExamRow: View {
    let group: DeadlineGroup
    let openPrep: () -> Void
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        let cal = store.calendar
        let days = max(0, cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: group.start)).day ?? 0)
        HStack(spacing: Space.m) {
            VStack(spacing: 0) {
                Text("\(days)").font(.rounded(18, .bold))
                Text(days == 1 ? "day" : "days").font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary)
            }
            .frame(width: 44, height: 44)
            .background(Countdown.color(to: group.start).opacity(0.14), in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(group.title).font(.rounded(14, .semibold)).lineLimit(1)
                Text(metaLine(group.course, Fmt(tz: store.timeZone).string(group.start, group.allDay ? "EEE MMM d" : "EEE MMM d, h:mm a")))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: Space.s)
            Button("Prep", action: openPrep)
                .buttonStyle(PillButtonStyle())
        }
    }
}
