import SwiftUI

// MARK: - When the weekly shift report arrives

enum ReportDay: String, Codable, CaseIterable, Identifiable {
    case friday, sunday, monday

    var id: String { rawValue }

    var title: String {
        switch self {
        case .friday: return "Friday evening"
        case .sunday: return "Sunday evening"
        case .monday: return "Monday morning"
        }
    }

    var short: String {
        switch self {
        case .friday: return "Friday"
        case .sunday: return "Sunday"
        case .monday: return "Monday"
        }
    }

    /// Which days it's about.
    var span: String {
        switch self {
        case .friday: return "School week"
        case .sunday: return "Whole week"
        case .monday: return "Week ahead"
        }
    }

    var blurb: String {
        switch self {
        case .friday: return "A look back on the work week: what you finished and missed Monday to Friday, before the weekend starts."
        case .sunday: return "A look back on the entire week, weekend included, so you start Monday with a clean slate."
        case .monday: return "A look forward at the new week: what's due each day, your busiest day and any exams coming up."
        }
    }

    /// Calendar weekday (1 = Sunday).
    var weekday: Int {
        switch self {
        case .friday: return 6
        case .sunday: return 1
        case .monday: return 2
        }
    }

    var hour: Int { self == .monday ? 7 : 19 }
    var looksAhead: Bool { self == .monday }
}

// MARK: - Building the reports

enum Report {
    static func duration(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes)m" }
        let h: Int = minutes / 60
        let m: Int = minutes % 60
        if m == 0 { return "\(h)h" }
        return "\(h)h \(m)m"
    }

    struct Daily {
        var date: Date
        var served: [DeadlineGroup]
        var stillDue: [DeadlineGroup]
        var slipped: [DeadlineGroup]
        var tomorrow: [DeadlineGroup]
        var cookedMinutes: Int
        var missedCount: Int

        var summary: String {
            let ticketWord: String = served.count == 1 ? "ticket" : "tickets"
            var s: String = "You finished \(served.count) \(ticketWord) today"
            s += cookedMinutes > 0 ? " and focused for \(Report.duration(cookedMinutes))." : "."
            var bits: [String] = []
            if !stillDue.isEmpty { bits.append("\(stillDue.count) still due later today") }
            if !slipped.isEmpty {
                let its: String = slipped.count == 1 ? "its" : "their"
                bits.append("\(slipped.count) slipped past \(its) time")
            }
            if bits.isEmpty {
                s += " Nothing else is due today."
            } else {
                s += " " + bits.joined(separator: ", and ") + "."
            }
            if let t = tomorrow.first {
                s += " Tomorrow: " + t.title
                s += tomorrow.count > 1 ? " and \(tomorrow.count - 1) more." : "."
            }
            return s
        }
    }

    struct Tile: Identifiable {
        let id = UUID()
        let label: String
        let value: String
        let color: Color
    }

    struct Bar: Identifiable {
        let id = UUID()
        let station: StationDef
        let count: Int
    }

    struct Note: Identifiable {
        let id = UUID()
        let label: String
        let text: String
        let color: Color
    }

    struct Weekly {
        var mode: ReportDay
        var start: Date
        var end: Date
        var heading: String
        var caption: String
        var tiles: [Tile]
        var barsTitle: String
        var bars: [Bar]
        var listTitle: String
        var list: [DeadlineGroup]
        /// The ones there's no room for.
        var rest: [DeadlineGroup] = []
        var listIsBad: Bool
        var notes: [Note]

        var notificationBody: String {
            if mode.looksAhead {
                return tiles.map { "\($0.value) \($0.label.lowercased())" }.prefix(3).joined(separator: " · ")
            }
            return tiles.prefix(3).map { "\($0.label): \($0.value)" }.joined(separator: " · ")
        }
    }

    /// (`anytime` are the ones without a due date. Finishing one counts like any other.)
    @MainActor
    static func daily(groups: [DeadlineGroup], anytime: [DeadlineGroup] = [], completions: CompletionStore, cal: Calendar, now: Date = Date()) -> Daily {
        let today = cal.startOfDay(for: now)
        let tomorrow = cal.date(byAdding: .day, value: 1, to: today) ?? today
        let dayAfter = cal.date(byAdding: .day, value: 1, to: tomorrow) ?? tomorrow
        let tasks = groups.filter { $0.isTask && !completions.isVoided($0) }
        let served = (tasks + anytime.filter { !completions.isVoided($0) }).filter { g in
            guard completions.isDone(g) else { return false }
            if let t = completions.items[g.taskKey] { return t.completedAt >= today && t.completedAt < tomorrow }
            return false
        }
        let dueToday = tasks.filter { !completions.isDone($0) && $0.start >= today && $0.start < tomorrow }
        // (What you've put off yourself hasn't slipped.)
        let late = dueToday.filter { $0.due(cal: cal, now: now) < now && !completions.isHeld($0, now: now) }
        return Daily(
            date: today,
            served: served,
            stillDue: dueToday.filter { $0.due(cal: cal, now: now) >= now },
            slipped: late,
            tomorrow: tasks.filter { !completions.isDone($0) && !completions.isHeld($0, now: now) && $0.start >= tomorrow && $0.start < dayAfter },
            cookedMinutes: completions.cookedMinutes(from: today, to: tomorrow),
            missedCount: Rail.missed(groups: groups, completions: completions, cal: cal, now: now).count
        )
    }

    /// The week a report covers. Friday and Sunday look back on the Monday-to-Friday or Monday-to-Sunday week you're in;
    /// Monday looks at the week starting today, or the coming Monday if it isn't Monday yet.
    static func window(_ mode: ReportDay, cal: Calendar, now: Date) -> (start: Date, end: Date) {
        let today = cal.startOfDay(for: now)
        let sinceMonday = (cal.component(.weekday, from: today) + 5) % 7
        let thisMonday = cal.date(byAdding: .day, value: -sinceMonday, to: today) ?? today
        switch mode {
        case .friday:
            return (thisMonday, cal.date(byAdding: .day, value: 5, to: thisMonday) ?? today)
        case .sunday:
            return (thisMonday, cal.date(byAdding: .day, value: 7, to: thisMonday) ?? today)
        case .monday:
            let start = sinceMonday == 0 ? today : (cal.date(byAdding: .day, value: 7, to: thisMonday) ?? today)
            return (start, cal.date(byAdding: .day, value: 7, to: start) ?? start)
        }
    }

    @MainActor
    static func weekly(_ mode: ReportDay, groups: [DeadlineGroup], anytime: [DeadlineGroup] = [], completions: CompletionStore, config: Config, cal: Calendar, now: Date = Date()) -> Weekly {
        let w = window(mode, cal: cal, now: now)
        let fmt = Fmt(tz: cal.timeZone)
        let lastDay = cal.date(byAdding: .day, value: -1, to: w.end) ?? w.end
        let range = fmt.string(w.start, "EEE MMM d") + " – " + fmt.string(lastDay, "EEE MMM d")
        let stations = Stations.list(config)
        let inWeek = groups.filter { $0.isTask && !completions.isVoided($0) && $0.start >= w.start && $0.start < w.end }
        let green = Theme.accent, red = Theme.late, blue = Theme.second, gold = Theme.gold, orange = Theme.soon

        func bars(_ list: [DeadlineGroup]) -> [Bar] {
            stations.map { st in Bar(station: st, count: list.filter { Rail.station($0, stations).id == st.id }.count) }.filter { $0.count > 0 }
        }

        if mode.looksAhead {
            let due = inWeek.filter { !completions.isDone($0) && !completions.isHeld($0, now: now) }.sorted { $0.start < $1.start }
            let perDay = Dictionary(grouping: due) { cal.startOfDay(for: $0.start) }
            let busiest = perDay.max { a, b in a.value.count < b.value.count || (a.value.count == b.value.count && a.key > b.key) }
            let exams = due.filter { Stations.isExam($0, in: stations) }
            var notes: [Note] = []
            let lead: Int = max(config.examHeadsUpDays, 1)
            let dayWord: String = lead == 1 ? "day" : "days"
            for g in exams {
                let from: Date = cal.date(byAdding: .day, value: -lead, to: cal.startOfDay(for: g.start)) ?? g.start
                let begin: String = from < now ? "today" : "\(fmt.string(from, "EEE MMM d")) (\(lead) \(dayWord) before)"
                let text: String = "\(g.title) is \(fmt.string(g.start, "EEEE")). Start reviewing \(begin)."
                notes.append(Note(label: "Exam heads-up", text: text, color: blue))
            }
            var busiestDay: String = "—"
            if let b = busiest {
                busiestDay = fmt.string(b.key, "EEE")
                if b.value.count > 1 {
                    let text: String = "\(fmt.string(b.key, "EEEE")) has \(b.value.count) tickets. Fire one of them early."
                    notes.append(Note(label: "Plan ahead", text: text, color: gold))
                }
            }
            let firedCount: Int = due.filter { completions.isFired($0) }.count
            let tiles: [Tile] = [
                Tile(label: "Due this week", value: "\(due.count)", color: blue),
                Tile(label: "Exams", value: "\(exams.count)", color: red),
                Tile(label: "Busiest day", value: busiestDay, color: gold),
                Tile(label: "Cooking", value: "\(firedCount)", color: orange)
            ]
            return Weekly(
                mode: mode, start: w.start, end: w.end,
                heading: "The week ahead: " + range,
                caption: "A look forward at the new week, sent Monday morning.",
                tiles: tiles,
                barsTitle: "Coming up by station", bars: bars(due),
                listTitle: "Day by day", list: Array(due.prefix(8)), rest: Array(due.dropFirst(8)), listIsBad: false,
                notes: notes)
        }

        // What you finished this week, whenever it's due, like the day's.
        let served = (groups.filter { $0.isTask } + anytime).filter { g in
            guard !completions.isVoided(g), completions.isDone(g) else { return false }
            guard let at = completions.items[g.taskKey]?.completedAt else { return false }
            return at >= w.start && at < w.end
        }
        let missed = inWeek.filter { !completions.isDone($0) && !completions.isHeld($0, now: now) && $0.due(cal: cal, now: now) < now }
        let open = inWeek.filter { !completions.isDone($0) && $0.due(cal: cal, now: now) >= now }
        let dated = served.filter { !$0.undated }
        let onTime = dated.filter { g in
            guard let t = completions.items[g.taskKey] else { return true }
            return t.completedAt <= g.due(cal: cal, now: now)
        }.count
        var perDay: [Date: Int] = [:]
        for g in served {
            guard let at = completions.items[g.taskKey]?.completedAt else { continue }
            perDay[cal.startOfDay(for: at), default: 0] += 1
        }
        let best = perDay.max { a, b in a.value < b.value || (a.value == b.value && a.key > b.key) }
        var notes: [Note] = []
        if let b = best {
            let word: String = b.value == 1 ? "ticket" : "tickets"
            notes.append(Note(label: "Best day", text: "\(fmt.string(b.key, "EEEE")): you finished \(b.value) \(word).", color: green))
        }
        if !missed.isEmpty {
            let word: String = missed.count == 1 ? "ticket" : "tickets"
            let tip: String = "\(missed.count) \(word) slipped. Start cooking two days before they're due so they don't sneak up."
            notes.append(Note(label: "Tip", text: tip, color: gold))
        }
        let cooked: Int = completions.cookedMinutes(from: w.start, to: w.end)
        var onTimeText: String = "—"
        if !dated.isEmpty {
            let pct: Int = Int((Double(onTime) / Double(dated.count) * 100).rounded())
            onTimeText = "\(pct)%"
        }
        let tiles: [Tile] = [
            Tile(label: "Done", value: "\(served.count)", color: green),
            Tile(label: "Missed", value: "\(missed.count)", color: red),
            Tile(label: "On time", value: onTimeText, color: blue),
            Tile(label: "Focused", value: duration(cooked), color: orange)
        ]
        let isFriday: Bool = mode == .friday
        let heading: String = (isFriday ? "Your school week: " : "Your week: ") + range
        let caption: String = isFriday ? "A look back on the work week, sent Friday evening." : "A look back on the entire week, sent Sunday evening."
        let leftover: [DeadlineGroup] = missed.isEmpty ? open : missed
        return Weekly(
            mode: mode, start: w.start, end: w.end,
            heading: heading,
            caption: caption,
            tiles: tiles,
            barsTitle: "Done by station", bars: bars(served),
            listTitle: missed.isEmpty ? "Still due this week" : "Missed: worth a follow-up",
            list: Array(leftover.prefix(6)), rest: Array(leftover.dropFirst(6)), listIsBad: !missed.isEmpty,
            notes: notes)
    }
}

// MARK: - The Report page

/// Your day and your week, printed on two receipts like a till's at the end of a shift.
struct ReportView: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var completions: CompletionStore
    @Binding var page: Page
    @Binding var selection: DeadlineGroup?
    @Binding var taskList: TaskListKind?
    /// The day the calendar opens on.
    @Binding var day: Date
    /// The week you're looking at, when it isn't the one your report comes for.
    @State private var other: ReportDay?

    var body: some View {
        let cal = store.calendar
        let mode: ReportDay = other ?? store.config.reportDay
        let why = EmptyReason.now(engine: engine, store: store)
        ScrollView {
            HStack(alignment: .top, spacing: Space.xl) {
                DaySlip(daily: Report.daily(groups: engine.groups, anytime: engine.anytime, completions: completions, cal: cal), why: why, selection: $selection, calendar: calendar)
                    .frame(minWidth: 280, idealWidth: 330, maxWidth: 360)
                VStack(alignment: .trailing, spacing: Space.m) {
                    Picker("Which week", selection: Binding(get: { mode }, set: { other = $0 })) {
                        ForEach(ReportDay.allCases) { d in Text(d.span).tag(d) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .modifier(RoomBar(shape: RoundedRectangle(cornerRadius: 11, style: .continuous), space: 5))
                    WeekSlip(weekly: Report.weekly(mode, groups: engine.groups, anytime: engine.anytime, completions: completions, config: store.config, cal: cal),
                             why: why, selection: $selection, missed: { taskList = .missing }, calendar: calendar)
                }
                .frame(minWidth: 420, idealWidth: 540, maxWidth: 620)
                // (In a narrow window today's makes room for it, or both would stick out at the sides.)
                .layoutPriority(1)
            }
            .padding(Space.page)
            .frame(maxWidth: .infinity)
        }
    }

    private func calendar(_ date: Date) {
        day = date
        page = .calendar
    }
}

/// Today: what you did, what's left, and what tomorrow brings.
private struct DaySlip: View {
    let daily: Report.Daily
    /// Whether an empty list means there's nothing to do.
    let why: EmptyReason
    @Binding var selection: DeadlineGroup?
    /// Opens the calendar on a day.
    let calendar: (Date) -> Void
    @EnvironmentObject var store: ConfigStore
    @Environment(\.railLook) private var look

    var body: some View {
        let cal = store.calendar
        let fmt = Fmt(tz: store.timeZone)
        let now = Date()
        let style = look.ticket
        ReportPaper(seed: 31, title: "Today", dates: fmt.string(daily.date, "EEE MMM d")) {
            VStack(spacing: 6) {
                ReportLine(name: "Done", value: "\(daily.served.count)", ink: style.print)
                if !daily.stillDue.isEmpty { ReportLine(name: "Still due", value: "\(daily.stillDue.count)", ink: style.soon) }
                if daily.missedCount > 0 { ReportLine(name: "Missed", value: "\(daily.missedCount)", ink: style.pen) }
                if daily.cookedMinutes > 0 { ReportLine(name: "Focused", value: Report.duration(daily.cookedMinutes), ink: style.print) }
            }
            TicketRule()
            if daily.served.isEmpty && daily.stillDue.isEmpty && daily.slipped.isEmpty {
                if why == .clear { Text("Nothing due today.").font(.hand(16)).foregroundStyle(look.ticket.hand) } else { PaperWhy(why: why) }
            }
            VStack(alignment: .leading, spacing: 1) {
                ForEach(daily.served) { g in ReportTask(group: g, when: "", ticked: true) { selection = g } }
                ForEach(daily.stillDue + daily.slipped) { g in
                    ReportTask(group: g, when: g.allDay ? "" : fmt.time(g.start), late: g.due(cal: cal) < now) { selection = g }
                }
            }
            if !daily.tomorrow.isEmpty {
                ReportHeading(text: "Tomorrow")
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(daily.tomorrow.prefix(5)) { g in
                        ReportTask(group: g, when: g.allDay ? "" : fmt.time(g.start)) { selection = g }
                    }
                    if daily.tomorrow.count > 5 { ReportMore(count: daily.tomorrow.count - 5) { calendar(daily.tomorrow[5].start) } }
                }
            }
        }
    }
}

/// A week: its numbers, how it splits over your stations, what's left of it, and a word of advice.
private struct WeekSlip: View {
    let weekly: Report.Weekly
    /// Whether an empty list means there's nothing to do.
    let why: EmptyReason
    @Binding var selection: DeadlineGroup?
    /// Opens the list of everything you missed.
    let missed: () -> Void
    /// Opens the calendar on a day.
    let calendar: (Date) -> Void
    @EnvironmentObject var store: ConfigStore
    @Environment(\.railLook) private var look

    var body: some View {
        let fmt = Fmt(tz: store.timeZone)
        let style = look.ticket
        ReportPaper(seed: 57, title: weekly.mode.span, dates: dates(fmt)) {
            VStack(spacing: 6) {
                ForEach(numbers) { t in ReportLine(name: t.label, value: t.value, ink: t.label == "Missed" ? style.pen : style.print) }
            }
            TicketRule()
            ReportHeading(text: weekly.barsTitle)
            if weekly.bars.isEmpty {
                // (When your tasks couldn't be read, that's under the next heading.)
                let ahead: String = why == .clear ? "Nothing due that week." : "Nothing here yet."
                Text(weekly.mode.looksAhead ? ahead : "Nothing done yet this week.").font(.hand(16)).foregroundStyle(look.ticket.hand)
            }
            VStack(spacing: 5) {
                let most: Int = weekly.bars.map { $0.count }.max() ?? 1
                ForEach(weekly.bars) { b in StationBarRow(bar: b, maxCount: most) }
            }
            ReportHeading(text: weekly.listTitle)
            if weekly.list.isEmpty {
                if why == .clear {
                    Text(weekly.mode.looksAhead ? "A quiet week." : "Nothing left over. Clean kitchen.").font(.hand(16)).foregroundStyle(look.ticket.hand)
                } else {
                    PaperWhy(why: why)
                }
            }
            VStack(alignment: .leading, spacing: 1) {
                ForEach(weekly.list) { g in
                    ReportTask(group: g, when: fmt.string(g.start, g.allDay ? "EEE MMM d" : "EEE h:mm a"), late: weekly.listIsBad) { selection = g }
                }
                if let next = weekly.rest.first {
                    ReportMore(count: weekly.rest.count) { if weekly.listIsBad { missed() } else { calendar(next.start) } }
                }
            }
            if !weekly.notes.isEmpty { advice }
        }
    }

    /// Only the numbers that say something. (Done always does.)
    private var numbers: [Report.Tile] {
        weekly.tiles.filter { $0.label == "Done" || !["0", "0m", "—"].contains($0.value) }
    }

    /// Written on it by hand.
    private var advice: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            TicketRule().padding(.bottom, Space.xs)
            ForEach(weekly.notes) { n in
                Text(n.label + ": " + n.text)
                    .font(.hand(15))
                    .foregroundStyle(look.ticket.hand)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func dates(_ fmt: Fmt) -> String {
        let last = store.calendar.date(byAdding: .day, value: -1, to: weekly.end) ?? weekly.end
        return fmt.string(weekly.start, "EEE MMM d") + " – " + fmt.string(last, "EEE MMM d")
    }
}

// MARK: - What a report's receipt is printed with

/// The receipt: its name and dates at the top, a thank-you and a barcode at the bottom. (Paper is light in Dark Mode too.)
private struct ReportPaper<Contents: View>: View {
    let seed: Int
    let title: String
    let dates: String
    @ViewBuilder let contents: () -> Contents
    @Environment(\.railLook) private var look

    var body: some View {
        let style = look.ticket
        let printer = style.room == nil
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(spacing: 3) {
                Text(printer ? title.uppercased() : title).font(style.font(20, weight: .bold)).accessibilityAddTraits(.isHeader)
                Text(printer ? dates.uppercased() : dates).font(style.font(11)).foregroundStyle(style.print.opacity(style.faint(0.72)))
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, Space.xs)
            TicketRule()
            contents()
            TicketRule()
            VStack(spacing: Space.s) {
                Text(printer ? "THANK YOU FOR SHOWING UP" : "Thank you for showing up").font(style.font(10, weight: .bold)).tracking(printer ? 0.6 : 0)
                ReceiptBarcode(seed: seed &* 7919 &+ PaperTone.seed(dates), height: 26, scale: 1, ink: style.print).accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, Space.xs)
        }
        .padding(EdgeInsets(top: 26, leading: 22, bottom: 30, trailing: 22))
        .foregroundStyle(style.print)
        .background(TicketPaper(seed: seed))
        .environment(\.colorScheme, .light)
    }
}

/// "DONE ........ 3"
private struct ReportLine: View {
    let name: String
    let value: String
    let ink: Color
    @Environment(\.railLook) private var look

    var body: some View {
        let style = look.ticket
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Text(style.room == nil ? name.uppercased() : name).font(style.font(12, weight: .semibold)).lineLimit(1)
            DotLeader(ink: style.print)
            Text(value).font(style.font(17, weight: .bold)).foregroundStyle(ink).lineLimit(1).fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name + ", " + value)
    }
}

private struct ReportHeading: View {
    let text: String
    @Environment(\.railLook) private var look

    var body: some View {
        let style = look.ticket
        Text(style.room == nil ? text.uppercased() : text)
            .font(style.font(10.5, weight: .bold))
            .foregroundStyle(style.print.opacity(style.faint(0.72)))
            .padding(.top, Space.xs)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A task on a report: a box (ticked when it's done), what it is, and when. Click it for its details.
private struct ReportTask: View {
    let group: DeadlineGroup
    let when: String
    var ticked = false
    var late = false
    let open: () -> Void
    @Environment(\.railLook) private var look

    var body: some View {
        let style = look.ticket
        Button(action: open) {
            HStack(spacing: Space.s) {
                ZStack {
                    HandBox().stroke(style.print.opacity(0.6), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
                    if ticked { HandTick().stroke(style.pen, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)) }
                }
                .frame(width: 11, height: 11)
                Text(metaLine(group.course, group.title))
                    .font(style.font(12))
                    .strikethrough(ticked)
                    .foregroundStyle(style.print.opacity(ticked ? style.faint(0.68) : 1))
                    .lineLimit(1)
                Spacer(minLength: Space.xs)
                Text(style.room == nil ? when.uppercased() : when)
                    .font(style.font(10.5, weight: late ? .bold : .regular))
                    .foregroundStyle(late ? style.pen : style.print.opacity(style.faint(0.72)))
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.vertical, Space.xs)
            .padding(.horizontal, Space.xs)
        }
        .buttonStyle(RowStyle(radius: Radius.s))
        .padding(.horizontal, -Space.xs)
        .accessibilityLabel(metaLine(ticked ? "Done" : nil, group.title, group.course, when))
    }
}

/// "+34 more", under a list that's longer than the paper. Click it to see them.
private struct ReportMore: View {
    let count: Int
    let open: () -> Void
    @Environment(\.railLook) private var look

    var body: some View {
        let style = look.ticket
        Button(action: open) {
            Text("+\(count) more")
                .font(style.font(12, weight: .semibold))
                .foregroundStyle(style.print.opacity(style.faint(0.72)))
                // (Under the names, past their boxes.)
                .padding(.leading, 11 + Space.s)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Space.xs)
                .contentShape(Rectangle())
        }
        .buttonStyle(RowStyle(radius: Radius.s))
        .padding(.horizontal, -Space.xs)
        .accessibilityLabel("\(count) more, see them")
    }
}

/// One bar in the weekly report: a station's name, a swipe of its highlighter, and the count.
struct StationBarRow: View {
    let bar: Report.Bar
    let maxCount: Int
    @Environment(\.railLook) private var look

    var body: some View {
        let style = look.ticket
        HStack(spacing: Space.s) {
            Text(bar.station.name).font(style.font(11.5)).lineLimit(1).frame(width: 96, alignment: .leading)
            GeometryReader { geo in
                let share: CGFloat = CGFloat(bar.count) / CGFloat(max(maxCount, 1))
                HighlighterShape()
                    // (On a room's paper they're all in its own ink.)
                    .fill(style.room == nil ? bar.station.marker : style.print.opacity(0.24))
                    .frame(width: max(8, geo.size.width * share))
            }
            .frame(height: 14)
            Text("\(bar.count)").font(style.font(11.5, weight: .bold)).frame(width: 24, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(bar.station.name + ", \(bar.count)")
    }
}
