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

    var blurb: String {
        switch self {
        case .friday: return "A look back on the work week: what you served and missed Monday to Friday, before the weekend starts."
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
            var s: String = "You served \(served.count) \(ticketWord) and cooked for \(Report.duration(cookedMinutes)) today."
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
        var listIsBad: Bool
        var notes: [Note]

        var notificationBody: String {
            if mode.looksAhead {
                return tiles.map { "\($0.value) \($0.label.lowercased())" }.prefix(3).joined(separator: " · ")
            }
            return tiles.prefix(3).map { "\($0.label): \($0.value)" }.joined(separator: " · ")
        }
    }

    @MainActor
    static func daily(groups: [DeadlineGroup], completions: CompletionStore, cal: Calendar, now: Date = Date()) -> Daily {
        let today = cal.startOfDay(for: now)
        let tomorrow = cal.date(byAdding: .day, value: 1, to: today) ?? today
        let dayAfter = cal.date(byAdding: .day, value: 1, to: tomorrow) ?? tomorrow
        let tasks = groups.filter { $0.isTask && !completions.isVoided($0) }
        let served = tasks.filter { g in
            guard completions.isDone(g) else { return false }
            if let t = completions.items[g.taskKey] { return t.completedAt >= today && t.completedAt < tomorrow }
            return false
        }
        let dueToday = tasks.filter { !completions.isDone($0) && $0.start >= today && $0.start < tomorrow }
        return Daily(
            date: today,
            served: served,
            stillDue: dueToday.filter { $0.due(cal: cal) >= now },
            slipped: dueToday.filter { $0.due(cal: cal) < now },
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
    static func weekly(_ mode: ReportDay, groups: [DeadlineGroup], completions: CompletionStore, config: Config, cal: Calendar, now: Date = Date()) -> Weekly {
        let w = window(mode, cal: cal, now: now)
        let fmt = Fmt(tz: cal.timeZone)
        let lastDay = cal.date(byAdding: .day, value: -1, to: w.end) ?? w.end
        let range = fmt.string(w.start, "EEE MMM d") + " – " + fmt.string(lastDay, "EEE MMM d")
        let stations = Stations.list(config)
        let inWeek = groups.filter { $0.isTask && !completions.isVoided($0) && $0.start >= w.start && $0.start < w.end }
        let green = Theme.green, red = Theme.red, blue = SourceKind.google.color, gold = Theme.gold, orange = Color(hex: 0xC77700)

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
                let text: String = "\(g.title) is \(fmt.string(g.start, "EEEE")). Start reviewing \(fmt.string(from, "EEE MMM d")) (\(lead) \(dayWord) before)."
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
                Tile(label: "On the fire", value: "\(firedCount)", color: orange)
            ]
            return Weekly(
                mode: mode, start: w.start, end: w.end,
                heading: "The week ahead: " + range,
                caption: "A look forward at the new week, sent Monday morning.",
                tiles: tiles,
                barsTitle: "Coming up by station", bars: bars(due),
                listTitle: "Day by day", list: Array(due.prefix(8)), listIsBad: false,
                notes: notes)
        }

        let served = inWeek.filter { completions.isDone($0) }
        let missed = inWeek.filter { !completions.isDone($0) && $0.due(cal: cal) < now }
        let open = inWeek.filter { !completions.isDone($0) && $0.due(cal: cal) >= now }
        let onTime = served.filter { g in
            guard let t = completions.items[g.taskKey] else { return true }
            return t.completedAt <= g.due(cal: cal)
        }.count
        var perDay: [Date: Int] = [:]
        for g in served {
            let day = cal.startOfDay(for: completions.items[g.taskKey]?.completedAt ?? g.start)
            perDay[day, default: 0] += 1
        }
        let best = perDay.max { a, b in a.value < b.value }
        var bestText: String = "No serves yet this week."
        if let b = best {
            let word: String = b.value == 1 ? "ticket" : "tickets"
            bestText = "\(fmt.string(b.key, "EEEE")): you served \(b.value) \(word)."
        }
        var notes: [Note] = [Note(label: "Best day", text: bestText, color: green)]
        if !missed.isEmpty {
            let word: String = missed.count == 1 ? "ticket" : "tickets"
            let tip: String = "\(missed.count) \(word) slipped. Try firing tickets two days before they're due so they don't sneak up."
            notes.append(Note(label: "Tip", text: tip, color: gold))
        }
        let cooked: Int = completions.cookedMinutes(from: w.start, to: w.end)
        var onTimeText: String = "—"
        if !served.isEmpty {
            let pct: Int = Int((Double(onTime) / Double(served.count) * 100).rounded())
            onTimeText = "\(pct)%"
        }
        let tiles: [Tile] = [
            Tile(label: "Served", value: "\(served.count)", color: green),
            Tile(label: "Missed", value: "\(missed.count)", color: red),
            Tile(label: "On time", value: onTimeText, color: blue),
            Tile(label: "Cooked", value: duration(cooked), color: orange)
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
            barsTitle: "Served by station", bars: bars(served),
            listTitle: missed.isEmpty ? "Carried into next week" : "Missed — worth a follow-up",
            list: Array(leftover.prefix(6)), listIsBad: !missed.isEmpty,
            notes: notes)
    }
}

// MARK: - The Report tab

struct ReportView: View {
    @EnvironmentObject var engine: SyncEngine
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var completions: CompletionStore
    @Binding var selection: DeadlineGroup?
    @State private var peek: ReportDay?

    var body: some View {
        let cal = store.calendar
        let fmt = Fmt(tz: store.timeZone)
        let mode = peek ?? store.config.reportDay
        let daily = Report.daily(groups: engine.groups, completions: completions, cal: cal)
        let weekly = Report.weekly(mode, groups: engine.groups, completions: completions, config: store.config, cal: cal)
        let stations = Stations.list(store.config)

        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                PageHeader("Report", subtitle: "How your day and week are going on the rail.")
                dailyCard(daily, stations: stations, fmt: fmt, cal: cal)
                weeklyCard(weekly, mode: mode, stations: stations, fmt: fmt)
            }
            .padding(Space.page)
            .frame(maxWidth: 920, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }

    func dailyCard(_ daily: Report.Daily, stations: [StationDef], fmt: Fmt, cal: Calendar) -> some View {
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Today").font(.rounded(18, .bold))
                Spacer()
                Text(fmt.string(daily.date, "EEEE, MMM d")).font(.caption).foregroundStyle(.secondary)
            }
            Text(daily.summary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                tile("Served", "\(daily.served.count)", Theme.green, small: true)
                tile("Due today", "\(daily.stillDue.count)", SourceKind.google.color, small: true)
                tile("Missed", "\(daily.missedCount)", Theme.red, small: true)
                tile("Cooked", Report.duration(daily.cookedMinutes), Color(hex: 0xC77700), small: true)
            }
            section("Today") {
                ForEach(daily.served) { g in line(g, stations, meta: "Served", bad: false, struck: true, fmt: fmt) }
                ForEach(daily.stillDue + daily.slipped) { g in
                    line(g, stations, meta: g.allDay ? "Today" : fmt.time(g.start), bad: g.due(cal: cal) < Date(), struck: false, fmt: fmt)
                }
                if daily.served.isEmpty && daily.stillDue.isEmpty && daily.slipped.isEmpty {
                    Text("Nothing due today.").foregroundStyle(.secondary)
                }
            }
            section("Tomorrow") {
                ForEach(daily.tomorrow.prefix(4)) { g in line(g, stations, meta: g.allDay ? "All day" : fmt.time(g.start), bad: false, struck: false, fmt: fmt) }
                if daily.tomorrow.isEmpty { Text("Nothing due tomorrow.").foregroundStyle(.secondary) }
            }
            Divider()
            Text(store.config.dailyReport
                 ? "Arrives as a notification every evening at \(clock(store.config.dailyReportMinute)). Change it in Settings → General."
                 : "The daily notification is off. Turn it on in Settings → General.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .card(padding: Space.xl)
        .frame(width: 400, alignment: .leading)

    }

    func weeklyCard(_ weekly: Report.Weekly, mode: ReportDay, stations: [StationDef], fmt: Fmt) -> some View {
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: Space.l) {
                Text("This week").font(.rounded(18, .bold))
                    .fixedSize()
                    .layoutPriority(1)
                Spacer(minLength: Space.l)
                Picker("Report day", selection: Binding(get: { peek ?? store.config.reportDay }, set: { peek = $0 })) {
                    ForEach(ReportDay.allCases) { d in
                        Text(dayLabel(d)).tag(d)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 260)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(weekly.heading).font(.headline)
                Text(weekly.caption).font(.callout).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                ForEach(weekly.tiles) { t in tile(t.label, t.value, t.color, small: false) }
            }
            HStack(alignment: .top, spacing: 18) {
                section(weekly.barsTitle) {
                    let maxN: Int = max(1, weekly.bars.map { $0.count }.max() ?? 1)
                    ForEach(weekly.bars) { b in
                        StationBarRow(bar: b, maxCount: maxN)
                    }
                    if weekly.bars.isEmpty { Text(weekly.mode.looksAhead ? "Nothing due this week." : "Nothing served this week yet.").foregroundStyle(.secondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                section(weekly.listTitle) {
                    ForEach(weekly.list) { g in
                        line(g, stations, meta: fmt.string(g.start, g.allDay ? "EEE MMM d" : "EEE MMM d, h:mm a"), bad: weekly.listIsBad, struck: false, fmt: fmt)
                    }
                    if weekly.list.isEmpty { Text(weekly.mode.looksAhead ? "A quiet week." : "Nothing left over. Clean kitchen.").foregroundStyle(.secondary) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(weekly.notes) { n in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(n.label).bold().foregroundStyle(n.color)
                    Text(n.text).fixedSize(horizontal: false, vertical: true)
                }
                .font(.callout)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(n.color.opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
            }
            Divider()
            Text("Arrives \(mode.short) at \(mode.hour == 7 ? "7:00 AM" : "7:00 PM"). You chose \(store.config.reportDay.short) in the setup quiz; change it in Settings → General.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .card(padding: Space.xl)
    }

    func dayLabel(_ d: ReportDay) -> String {
        d == store.config.reportDay ? d.short + " ★" : d.short
    }

    func clock(_ minute: Int) -> String {
        let h: Int = minute / 60
        let m: Int = minute % 60
        let h12: Int = h % 12 == 0 ? 12 : h % 12
        let ampm: String = h < 12 ? "AM" : "PM"
        return String(format: "%d:%02d %@", h12, m, ampm)
    }

    func tile(_ label: String, _ value: String, _ color: Color, small: Bool) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(size: small ? 20 : 26, weight: .heavy, design: .rounded)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, small ? 8 : 12)
        .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: small ? 8 : 10))
    }

    func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased()).font(.caption2.weight(.bold)).tracking(0.6).foregroundStyle(.secondary)
            content()
        }
    }

    func line(_ g: DeadlineGroup, _ stations: [StationDef], meta: String, bad: Bool, struck: Bool, fmt: Fmt) -> some View {
        let st = Rail.station(g, stations)
        return Button { selection = g } label: {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2).fill(st.paper)
                    .overlay(RoundedRectangle(cornerRadius: 2).stroke(st.ink))
                    .frame(width: 10, height: 10)
                Text(metaLine(g.course, g.title))
                    .strikethrough(struck)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Text(meta).font(.caption).foregroundStyle(bad ? Theme.red : Color.secondary).lineLimit(1)
            }
            .font(.callout)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// One bar in the weekly report: a station's name, a bar in its paper color and the count.
struct StationBarRow: View {
    let bar: Report.Bar
    let maxCount: Int

    var body: some View {
        HStack(spacing: 8) {
            Text(bar.station.name).font(.caption).frame(width: 88, alignment: .leading).lineLimit(1)
            GeometryReader { geo in
                let fraction: CGFloat = CGFloat(bar.count) / CGFloat(max(maxCount, 1))
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3).fill(Color.primary.opacity(0.08))
                    RoundedRectangle(cornerRadius: 3).fill(bar.station.paper)
                        .overlay(alignment: .trailing) { Rectangle().fill(bar.station.ink).frame(width: 2) }
                        .frame(width: geo.size.width * fraction)
                }
            }
            .frame(height: 12)
            Text("\(bar.count)").font(.caption.bold()).frame(width: 22, alignment: .trailing)
        }
    }
}
