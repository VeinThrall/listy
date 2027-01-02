import SwiftUI

// The home page: what's next, on the front ticket of a rail; the week ahead as seven small tickets beside it; one line to
// add a task; then the rest of today and tomorrow, your sticky notes, and the quizzes and exams coming up.

// MARK: - What it shows

/// The lists on Today, so that nothing is on the page twice.
struct TodayPlan {
    /// What's next: the next thing due, or with nothing coming, the last thing you missed.
    let first: DeadlineGroup?
    let today: [DeadlineGroup]
    let tomorrow: [DeadlineGroup]
    let anytime: [DeadlineGroup]
    let exams: [DeadlineGroup]

    /// `pinned`: the keys of tasks that are notes on the board further down the page.
    init(next: DeadlineGroup?, missed: [DeadlineGroup], today: [DeadlineGroup], tomorrow: [DeadlineGroup],
         anytime: [DeadlineGroup], exams: [DeadlineGroup], pinned: Set<String>) {
        let front = next ?? missed.first
        func others(_ list: [DeadlineGroup]) -> [DeadlineGroup] { list.filter { $0.id != front?.id } }
        first = front
        self.today = others(today)
        self.tomorrow = others(tomorrow)
        self.anytime = anytime.filter { !pinned.contains($0.taskKey) }
        self.exams = others(exams)
    }
}

/// What's on the front ticket.
enum TodayFirst: Equatable {
    case task(DeadlineGroup)
    /// Nothing's connected, and nothing's been added.
    case setUp
    /// The very first read is still going.
    case reading
    /// Nothing could be read, and why.
    case trouble(String)
    case clear

    static func of(_ first: DeadlineGroup?, nothingSetUp: Bool, waiting: Bool, everRead: Bool, problem: String?) -> TodayFirst {
        if let first { return .task(first) }
        // (Tasks of yours that couldn't be read aren't none.)
        if nothingSetUp && problem == nil { return .setUp }
        if waiting && !everRead { return .reading }
        if let problem { return .trouble(problem) }
        return .clear
    }

    /// For pictures of each (sample data only): `--demo-today setup`, `reading`, `trouble`, `allow` or `clear`.
    static var demo: TodayFirst? {
        guard Demo.isOn, let what = Demo.argument("--demo-today") else { return nil }
        switch what {
        case "setup": return .setUp
        case "reading": return .reading
        case "trouble": return .trouble("Listy isn't allowed to read your Mac's calendars any more. Allow it again in Connections.")
        case "allow": return .trouble(AppleCalendarService.askAgain)
        case "clear": return .clear
        default: return nil
        }
    }
}

/// One of the next seven days: what's still to do, and how much is done already.
struct GlanceDay: Identifiable {
    let date: Date
    let open: [DeadlineGroup]
    let done: Int
    /// There's a quiz or an exam still to come that day.
    let exam: Bool

    var id: Date { date }
    var count: Int { open.count + done }

    /// Today and the six days after it.
    static func week(from now: Date, cal: Calendar, tasks: [DeadlineGroup], isDone: (DeadlineGroup) -> Bool,
                     isExam: (DeadlineGroup) -> Bool) -> [GlanceDay] {
        let start = cal.startOfDay(for: now)
        return (0..<7).compactMap { n in
            guard let day = cal.date(byAdding: .day, value: n, to: start), let whole = cal.dateInterval(of: .day, for: day) else { return nil }
            // (Exams from Monday to Friday are on every day of it.)
            let due = tasks.filter { $0.occurs(in: whole) }
            let open = due.filter { !isDone($0) }
            return GlanceDay(date: day, open: open, done: due.count - open.count, exam: open.contains(where: isExam))
        }
    }

    /// "Thu Dec 24, 2 due", then what they are, one to a line.
    func words(_ fmt: Fmt, most: Int = 5) -> String {
        let day: String = fmt.string(date, "EEE MMM d")
        if count == 0 { return day + ", nothing due" }
        if open.isEmpty { return day + ", all done" }
        var lines: [String] = [day + ", \(open.count) due"]
        for g in open.prefix(most) {
            lines.append(g.title.count > 44 ? String(g.title.prefix(43)) + "…" : g.title)
        }
        if open.count > most { lines.append("+\(open.count - most)") }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Something's in the way

/// A line above the page: what's going on, and what to do about it.
struct WordStrip<Fix: View>: View {
    let symbol: String
    let words: String
    @ViewBuilder let fix: () -> Fix

    var body: some View {
        HStack(spacing: Space.m) {
            Symbol(symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .accessibilityHidden(true)
            Text(words).font(.callout).lineLimit(3)
            Spacer(minLength: Space.s)
            fix()
        }
        .card(padding: Space.m)
    }
}

/// Why your calendars can't be read, above what was on them the last time.
struct TroubleStrip: View {
    let why: String

    var body: some View {
        WordStrip(symbol: "exclamationmark.triangle", words: why) { TryAgain(why: why) }
    }
}

/// Reads your calendars again, or lets macOS ask you when that's what they're waiting for.
struct TryAgain: View {
    let why: String
    var prominent = false

    var body: some View {
        if EmptyFix.needsYes(.trouble(why)) {
            Button("Allow") { EmptyFix.run(.trouble(why)) }.buttonStyle(PillButtonStyle(prominent: true))
        } else {
            IconButton(symbol: "arrow.clockwise", name: "Try again", prominent: prominent) { EmptyFix.run(.trouble(why)) }
        }
    }
}

// MARK: - The page

struct TodayView: View {
    @Binding var page: Page
    @Binding var selection: DeadlineGroup?
    @Binding var taskList: TaskListKind?
    /// Where the calendar opens.
    @Binding var day: Date
    @EnvironmentObject var kitchen: Kitchen
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var completions: CompletionStore
    @ObservedObject private var files = StorageTrouble.shared
    @EnvironmentObject var gate: AccessGate
    /// What was wrong with the new invite that was pasted.
    @State private var inviteProblem: String?
    @AppStorage("prepSelection") private var prepSelection: String = ""
    @State private var undo: UndoOffer?
    /// (For the whole page: with the front ticket done, the first line moves up onto it.)
    @StateObject private var ticks = TickedLines()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let plan = self.plan
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                // (A room's rail is thicker than the kitchen's, and stands up closer to it.)
                header.padding(.bottom, store.config.room == nil ? 0 : Space.s)
                notice
                rail(plan)
                QuickLine(keeps: true)
                    .padding(.horizontal, Space.l)
                    .padding(.top, Space.m)
                    .padding(.bottom, Space.l)
                    .background(TicketPaper(seed: 21))
                    .environment(\.colorScheme, .light)
                lists(plan)
                if store.config.hasBoard { TodayBoard(selection: $selection) }
                if !plan.exams.isEmpty { examsCard(plan.exams) }
            }
            .padding(Space.page)
            .frame(maxWidth: 1120, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .undoSlip($undo)
        // (You went to another page: what's crossed out is done.)
        .onDisappear { ticks.goNow() }
    }

    private var plan: TodayPlan {
        let pinned = store.config.hasBoard ? Set(engine.manualTasks.filter { $0.board != nil }.map(\.id)) : []
        return TodayPlan(next: kitchen.next, missed: kitchen.missed, today: kitchen.today, tomorrow: kitchen.tomorrow,
                         anytime: kitchen.anytime, exams: kitchen.exams, pinned: pinned)
    }

    // MARK: The top

    private var header: some View {
        PageHeader(title: greeting, subtitle: Fmt(tz: store.timeZone).string(Date(), "EEEE, MMMM d")) {
            WeekTally(taskList: $taskList)
        }
    }

    private var greeting: String {
        let h = store.calendar.component(.hour, from: Date())
        let hello: String = h < 12 ? "Good morning" : (h < 18 ? "Good afternoon" : "Good evening")
        return hello
    }

    /// Something's in the way of your tasks: said above whatever else there is. (With nothing else, the front ticket
    /// says it.)
    @ViewBuilder private var notice: some View {
        if !engine.demo, let why = files.words {
            strip("externaldrive.badge.exclamationmark", why) {
                IconButton(symbol: "folder", name: "Show my data in Finder") { Storage.reveal(Storage.folder) }
            }
        }
        // (With sample data `--demo-invite soon` shows it, for a picture.)
        if let end = gate.endsSoon() ?? (Demo.isOn && Demo.argument("--demo-invite") != nil ? Date().addingTimeInterval(3 * 86_400) : nil) {
            let day: String = Fmt(tz: store.timeZone).string(end, "EEEE, MMMM d")
            strip("envelope", inviteProblem ?? "Your invite ends on \(day). Ask the person who invited you for a new one, and paste it here.") {
                // (macOS's own Paste button, so it never has to ask whether Listy may read the clipboard.)
                PasteButton(payloadType: String.self) { pasted in
                    Task { @MainActor in inviteProblem = gate.renew(pasted.first ?? "") }
                }
                .buttonBorderShape(.capsule)
            }
        }
        if case .task = first, !engine.demo, let why = engine.problem { TroubleStrip(why: why) }
    }

    private func strip<Fix: View>(_ symbol: String, _ words: String, @ViewBuilder fix: @escaping () -> Fix) -> some View {
        WordStrip(symbol: symbol, words: words, fix: fix)
    }

    // MARK: The rail

    private var first: TodayFirst {
        if let demo = TodayFirst.demo { return demo }
        // (Just opened, the first read hasn't begun yet. That isn't "nothing to do", and neither are tasks of yours that couldn't
        // be read.)
        let waiting = store.config.readsAnything && engine.problem == nil
        return TodayFirst.of(plan.first, nothingSetUp: nothingSetUp, waiting: waiting, everRead: engine.lastSync != nil, problem: files.tasks ?? engine.problem)
    }

    private var nothingSetUp: Bool {
        let c = store.config
        return !c.readsAnything && engine.manualTasks.isEmpty && engine.groups.isEmpty && !engine.demo
    }

    /// What's next on the front ticket, and the next seven days beside it.
    private func rail(_ plan: TodayPlan) -> some View {
        let now = Date()
        let cal = store.calendar
        let fmt = Fmt(tz: store.timeZone)
        return VStack(alignment: .leading, spacing: 0) {
            RailBar(inset: 0)
            FrontAndDays {
                front.frame(maxWidth: .infinity, alignment: .top)
                ForEach(week(now: now, cal: cal)) { d in
                    DayTicket(day: d, today: cal.isDate(d.date, inSameDayAs: now), fmt: fmt) {
                        day = d.date
                        page = .calendar
                    }
                }
            }
            .padding(.horizontal, 18)
            // (What they hang by sits in the rail's groove.)
            .padding(.top, -14)
        }
        .animation(reduceMotion ? .easeOut(duration: 0.12) : .easeInOut(duration: 0.28), value: first)
    }

    private func week(now: Date, cal: Calendar) -> [GlanceDay] {
        let stations = Stations.list(store.config)
        let tasks = engine.groups.filter { $0.isTask && !completions.isParked($0, now: now) }
        return GlanceDay.week(from: now, cal: cal, tasks: tasks, isDone: { completions.isDone($0) },
                              isExam: { Stations.isExam($0, in: stations) || $0.kind == "Quiz" })
    }

    @ViewBuilder private var front: some View {
        switch first {
        case .task(let g):
            NextTicket(group: g, exam: isExam(g), onDone: { tick(g) }, onOpen: { selection = g }, onPrep: { prepare(g) })
                .tickable(g, ticks)
                .id(g.taskKey)
                .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.feedIn)
        case .setUp:
            FrontPaper(seed: 5) {
                SlipWords(title: "Nothing here yet", detail: "Type a task below, or connect your calendars.")
                Button("Connect") { page = .connections }.buttonStyle(PillButtonStyle(prominent: true))
            }
        case .reading:
            FrontPaper(seed: 5) {
                SlipWords(title: "Reading your tasks", detail: "The first time takes a moment.")
                ProgressView().controlSize(.small)
            }
        case .trouble(let why):
            FrontPaper(seed: 5) {
                // (The tasks you typed in are in a file of their own, and that can be what's wrong.)
                SlipWords(title: files.tasks == nil ? "Couldn't read your calendars" : "Couldn't read your tasks", detail: why)
                TryAgain(why: why, prominent: true)
            }
        case .clear:
            FrontPaper(seed: 7) {
                SlipWords(title: "Kitchen's clean", detail: "Nothing cooking.", hand: true)
                RubberStamp(text: "DONE", color: store.config.lookNow.ticket.pen, angle: -7, size: 13)
            }
        }
    }

    private func isExam(_ g: DeadlineGroup) -> Bool {
        g.kind == "Quiz" || Stations.isExam(g, in: Stations.list(store.config))
    }

    private func prepare(_ g: DeadlineGroup) {
        prepSelection = g.taskKey
        page = .prep
    }

    /// Done from anywhere on the page: it goes on the spike (when there's a rail), and a slip offers to take it back.
    private func tick(_ g: DeadlineGroup) {
        ticks.tick(g) { ticked in
            let all = TaskFind.still(ticked, engine: engine, completions: completions)
            guard !all.isEmpty else { return }
            for g in all { completions.toggle(g, cal: store.calendar, spike: store.config.hasRail) }
            undo = UndoOffer(text: UndoSlip.done(all), undo: { for g in all { completions.undo(g.taskKey) } })
        }
    }

    // MARK: Under it

    @ViewBuilder private func lists(_ plan: TodayPlan) -> some View {
        let due: Bool = !plan.today.isEmpty || !plan.tomorrow.isEmpty
        if due || !plan.anytime.isEmpty {
            SideBySide(spacing: Space.l) {
                if due {
                    VStack(alignment: .leading, spacing: Space.m) {
                        if !plan.today.isEmpty { rows("Today", "sun.max", plan.today, most: 6) }
                        if !plan.tomorrow.isEmpty { rows("Tomorrow", "sunrise", plan.tomorrow, most: 4) }
                    }
                    .card()
                }
                if !plan.anytime.isEmpty {
                    rows("No due date", "infinity", plan.anytime, most: 4).card()
                }
            }
        }
    }

    private func rows(_ title: String, _ symbol: String, _ list: [DeadlineGroup], most: Int) -> some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            SectionHeading(title: title, symbol: symbol) {
                if list.count > most {
                    Button { page = .orders } label: {
                        HStack(spacing: 3) {
                            Text("\(list.count)").monospacedDigit()
                            Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold))
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, Space.s)
                        .frame(height: 24)
                    }
                    .buttonStyle(RowStyle(radius: Radius.s))
                    .instantName("See all \(list.count)")
                }
            }
            .padding(.bottom, Space.xs)
            ForEach(list.prefix(most)) { g in
                TaskRow(group: g, onDone: { tick(g) }, open: { selection = g })
                    .tickable(g, ticks)
            }
        }
    }

    private func examsCard(_ exams: [DeadlineGroup]) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionHeading("Quizzes & exams", symbol: "graduationcap")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: Space.s, alignment: .top)], alignment: .leading, spacing: Space.xs) {
                ForEach(exams.prefix(6)) { g in
                    ExamRow(group: g) { prepare(g) }
                }
            }
        }
        .card()
    }
}

// MARK: - Side by side

/// The front ticket, and the days beside it on the same rail. (Two rows inside each other would ask every line of print how
/// wide it could be nine times over for each new width. This works it out and asks once.)
struct FrontAndDays: Layout {
    /// How wide the front ticket and a day are, on a rail this long.
    static func widths(_ rail: CGFloat, days: Int) -> (front: CGFloat, day: CGFloat) {
        let front = min(max((rail - Space.xl) / 2, 290), 420)
        guard days > 0 else { return (front, 0) }
        let rest = rail - Space.xl - front - Space.s * CGFloat(days - 1)
        return (front, min(max(rest / CGFloat(days), 0), 74))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rail = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 1040, height: 0)).width
        let w = Self.widths(min(rail, 4000), days: subviews.count - 1)
        let tall = subviews.indices.map { subviews[$0].sizeThatFits(ProposedViewSize(width: $0 == 0 ? w.front : w.day, height: nil)).height }
        return CGSize(width: rail, height: tall.max() ?? 0)
    }

    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let w = Self.widths(b.width, days: subviews.count - 1)
        var x = b.minX
        for i in subviews.indices {
            let wide = i == 0 ? w.front : w.day
            subviews[i].place(at: CGPoint(x: x, y: b.minY), proposal: ProposedViewSize(width: wide, height: nil))
            x += wide + (i == 0 ? Space.xl : Space.s)
        }
    }
}

/// Next to each other from the top, each as wide as the others.
struct SideBySide: Layout {
    let spacing: CGFloat

    private func wide(_ all: CGFloat, _ n: Int) -> CGFloat { max(0, (min(all, 4000) - spacing * CGFloat(n - 1)) / CGFloat(max(n, 1))) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let all = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 1040, height: 0)).width
        let each = ProposedViewSize(width: wide(all, subviews.count), height: nil)
        return CGSize(width: all, height: subviews.map { $0.sizeThatFits(each).height }.max() ?? 0)
    }

    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let w = wide(b.width, subviews.count)
        for i in subviews.indices {
            subviews[i].place(at: CGPoint(x: b.minX + CGFloat(i) * (w + spacing), y: b.minY), proposal: ProposedViewSize(width: w, height: nil))
        }
    }
}

// MARK: - This week in numbers

/// Done, still to do, and missed: three numbers with their symbols, and each opens its list. The words in front change
/// how far ahead they count.
struct WeekTally: View {
    @Binding var taskList: TaskListKind?
    @EnvironmentObject var kitchen: Kitchen
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        let o = kitchen.overview
        HStack(spacing: 0) {
            Menu {
                Picker("Count", selection: $store.config.overviewRange) {
                    ForEach(OverviewRange.allCases) { r in Text(r.title).tag(r) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                HStack(spacing: Space.xs) {
                    Text(store.config.overviewRange.title).font(.system(size: 12, weight: .medium))
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
                }
                .foregroundStyle(Theme.quiet)
                .padding(.horizontal, Space.s)
                .frame(height: 38)
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .help("Change how far ahead this counts")
            // (A longer one has tasks in it that haven't been read yet.)
            .onChange(of: store.config.overviewRange) { AppModel.shared.refresh() }
            number(o.completed.count, "checkmark.circle.fill", Theme.ink, "done") { taskList = .completed }
            number(o.pending.count, "circle", Theme.quiet, "to do") { taskList = .pending }
            if !kitchen.missed.isEmpty {
                number(kitchen.missed.count, "exclamationmark.circle.fill", Theme.late, "missed") { taskList = .missing }
            }
        }
        .padding(.horizontal, Space.xs)
        .background { if let veil = store.cardVeil { Capsule().fill(veil) } }
        .bar(store.config.room, Capsule(), else: store.cardFill)
        .overlay { if store.config.room == nil { Capsule().strokeBorder(Theme.hairline, lineWidth: 0.75) } }
        .fixedSize()
    }

    private func number(_ n: Int, _ symbol: String, _ color: Color, _ what: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Symbol(symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(color)
                Text("\(n)").font(.system(size: 13, weight: .semibold).monospacedDigit())
            }
            .padding(.horizontal, Space.s)
            .frame(height: 38)
        }
        .buttonStyle(RowStyle(radius: 19))
        .instantName("\(n) \(what)")
    }
}

// MARK: - Paper on the rail

/// The front ticket's paper, on its two clips. (Printed paper is light in Dark Mode too, and so is what's on it.)
private struct FrontPaper<Words: View>: View {
    let seed: Int
    @ViewBuilder let words: () -> Words
    @Environment(\.railLook) private var look
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                RailClip()
                Spacer()
                RailClip()
            }
            .padding(.horizontal, 44)
            // (A room's clips are as dark as its rail.)
            .environment(\.colorScheme, look.room == nil ? .light : scheme)
            .zIndex(1)
            VStack(alignment: .leading, spacing: 10) { words() }
                .padding(EdgeInsets(top: 18, leading: 18, bottom: 20, trailing: 18))
                .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
                .foregroundStyle(look.ticket.print)
                .background(TicketPaper(seed: seed))
                .padding(.top, -6)
        }
        .environment(\.colorScheme, .light)
    }
}

/// Two lines on the front ticket when there's no task to print.
private struct SlipWords: View {
    let title: String
    let detail: String
    /// The second line is written by hand.
    var hand = false
    @Environment(\.railLook) private var look

    var body: some View {
        let style = look.ticket
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).font(style.font(19, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
            Text(detail)
                .font(hand ? .hand(18) : style.font(12))
                .foregroundStyle(hand ? style.hand : style.print.opacity(style.faint(0.72)))
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// What's next, printed big. The title opens its details; the box marks it done.
private struct NextTicket: View {
    let group: DeadlineGroup
    let exam: Bool
    let onDone: () -> Void
    let onOpen: () -> Void
    let onPrep: () -> Void
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var completions: CompletionStore
    @Environment(\.railLook) private var look

    var body: some View {
        let now = Date()
        let due = group.due(cal: store.calendar)
        let seed = PaperTone.seed(group.taskKey)
        let style = look.ticket
        FrontPaper(seed: seed) {
            TicketHead(number: Rail.number(seed), station: Rail.station(group, Stations.list(store.config)), countdown: Countdown.text(to: due, now: now),
                       ink: style.countdown(due: due, undated: false, now: now), style: style, big: true)
            TicketRule()
            Button(action: onOpen) { words(due: due, now: now) }
                .buttonStyle(RowStyle(radius: Radius.s))
                .help("Details")
            if let since = completions.fired[group.taskKey] {
                HStack(spacing: Space.xs) {
                    FlickerFlame(style: style, size: 11)
                    let time: String = Fmt(tz: store.timeZone).time(since)
                    Text(look.room == nil ? "COOKING · " + time.uppercased() : "Cooking since " + time)
                }
                .font(style.font(11, weight: .bold))
                .foregroundStyle(style.soon)
            }
            TicketRule()
            bottom
        }
    }

    private func words(due: Date, now: Date) -> some View {
        let when: String = Fmt(tz: store.timeZone).string(group.start, group.allDay ? "EEE MMM d" : "EEE MMM d, h:mm a")
        let style = look.ticket
        return HStack(alignment: .bottom, spacing: Space.s) {
            VStack(alignment: .leading, spacing: 5) {
                Text(group.title)
                    .font(style.font(21, weight: .semibold))
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .crossedWhenTicked()
                Text(metaLine(group.course, when))
                    .font(style.font(11.5))
                    .foregroundStyle(style.print.opacity(style.faint(0.72)))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if let stamp = PaperDue.stamp(due: due, undated: false, now: now) {
                RubberStamp(text: stamp, color: style.pen, angle: stamp == "LATE" ? -8 : 6, size: 12)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    private var bottom: some View {
        let style = look.ticket
        return HStack(spacing: Space.s) {
            HandCheckButton(ink: style.print, tickInk: style.pen, size: 24, help: "Done", action: onDone)
                .padding(.leading, -6)
            Spacer(minLength: 0)
            if exam {
                Button(action: onPrep) { Image(systemName: "graduationcap") }
                    .buttonStyle(PrintedIconStyle(tint: style.hand))
                    .instantName("Its prep pack")
            }
            Button { AppModel.shared.focus(on: group) } label: { Image(systemName: "timer") }
                .buttonStyle(PrintedIconStyle(tint: style.print))
                .instantName("Focus on this")
        }
    }
}

/// One of the next seven days as a small ticket: a box for each thing due, ticked when it's done. The busier the day, the
/// longer it hangs.
private struct DayTicket: View {
    let day: GlanceDay
    let today: Bool
    let fmt: Fmt
    let open: () -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.railLook) private var look
    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    static let most = 5

    var body: some View {
        let style = look.ticket
        let name: String = today ? "Today" : fmt.string(day.date, "EEE")
        Button(action: open) {
            VStack(spacing: 0) {
                // (A room's clips are as dark as its rail.)
                RailClip().environment(\.colorScheme, look.room == nil ? .light : scheme).zIndex(1)
                VStack(spacing: 3) {
                    Text(style.room == nil ? name.uppercased() : name)
                        .font(style.font(style.room == nil ? 9.5 : 11, weight: .bold))
                        .foregroundStyle(today ? style.pen : style.print.opacity(style.faint(0.7)))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(fmt.string(day.date, "d")).font(style.font(18, weight: .bold))
                    if day.count > 0 { boxes }
                }
                .padding(EdgeInsets(top: 14, leading: 6, bottom: 14, trailing: 6))
                .frame(maxWidth: .infinity)
                .foregroundStyle(style.print)
                .background(TicketPaper(seed: 40 + Int(day.date.timeIntervalSince1970 / 86_400) % 60))
                .padding(.top, -6)
            }
            .environment(\.colorScheme, .light)
            .offset(y: hovering ? 2 : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowStyle(wash: false))
        .frame(maxWidth: 74)
        .onHover { h in withAnimation(still ? nil : .easeOut(duration: 0.12)) { hovering = h } }
        .instantName(day.words(fmt))
    }

    private var boxes: some View {
        VStack(spacing: 4) {
            TicketRule().padding(.vertical, 3)
            if day.exam {
                Image(systemName: "graduationcap.fill").font(.system(size: 10)).foregroundStyle(look.ticket.hand)
            }
            ForEach(0..<min(day.count, Self.most), id: \.self) { i in box(ticked: i < day.done) }
            if day.count > Self.most {
                Text("+\(day.count - Self.most)").font(look.ticket.font(10, weight: .bold))
            }
        }
    }

    private func box(ticked: Bool) -> some View {
        ZStack {
            HandBox().stroke(look.ticket.print.opacity(0.6), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
            if ticked { HandTick().stroke(look.ticket.pen, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)) }
        }
        .frame(width: 11, height: 11)
    }
}

// MARK: - Quizzes and exams

/// A quiz or exam with its countdown; click it for its prep pack.
struct ExamRow: View {
    let group: DeadlineGroup
    let openPrep: () -> Void
    @EnvironmentObject var store: ConfigStore

    var body: some View {
        let cal = store.calendar
        let days = max(0, cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: group.start)).day ?? 0)
        Button(action: openPrep) {
            HStack(spacing: Space.m) {
                VStack(spacing: -1) {
                    Text("\(days)")
                        .font(.system(size: 17, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(days <= 3 ? Countdown.color(to: group.due(cal: cal)) : Color.primary)
                    Text(days == 1 ? "day" : "days").font(.system(size: 9.5, weight: .medium)).foregroundStyle(Theme.quiet)
                }
                .frame(width: 42, height: 42)
                .background(Theme.fill, in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(group.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Text(metaLine(group.course, Fmt(tz: store.timeZone).string(group.start, "EEE MMM d")))
                        .font(.caption)
                        .foregroundStyle(Theme.quiet)
                        .lineLimit(1)
                }
                Spacer(minLength: Space.s)
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.quiet)
            }
            .padding(Space.xs)
        }
        .buttonStyle(RowStyle())
        .help("Its prep pack")
    }
}
