import SwiftUI
import AppKit

enum CalMode: String, CaseIterable, Identifiable {
    case week = "Week", month = "Month"
    var id: String { rawValue }
}

/// Which days the calendar shows. No views here, so it can be tested.
enum CalDays {
    /// The seven days of the week `day` is in.
    static func week(of day: Date, cal: Calendar) -> [Date] {
        let start = cal.dateInterval(of: .weekOfYear, for: day)?.start ?? cal.startOfDay(for: day)
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    /// Whole weeks that hold the month `day` is in: as many as it needs, four to six.
    static func month(of day: Date, cal: Calendar) -> [Date] {
        let month = cal.dateInterval(of: .month, for: day)
        let first = month?.start ?? cal.startOfDay(for: day)
        let end = month?.end ?? first
        var out: [Date] = []
        var from = cal.dateInterval(of: .weekOfYear, for: first)?.start ?? first
        while from < end, out.count < 42 {
            out += week(of: from, cal: cal)
            guard let next = cal.date(byAdding: .day, value: 7, to: from) else { break }
            from = next
        }
        return out
    }

    /// What's on a day.
    static func things(on day: Date, _ groups: [DeadlineGroup], cal: Calendar) -> [DeadlineGroup] {
        guard let whole = cal.dateInterval(of: .day, for: day) else { return [] }
        return groups.filter { $0.occurs(in: whole) }
    }

    /// Whether there's nothing at all on these days.
    static func areBare(_ days: [Date], _ groups: [DeadlineGroup], cal: Calendar) -> Bool {
        let whole = days.compactMap { cal.dateInterval(of: .day, for: $0) }
        return !groups.contains { g in whole.contains { g.occurs(in: $0) } }
    }

    /// Whether today is among the days being shown.
    static func showsToday(_ day: Date, mode: CalMode, cal: Calendar, now: Date) -> Bool {
        cal.isDate(day, equalTo: now, toGranularity: mode == .week ? .weekOfYear : .month)
    }
}

/// What's on days further off than Listy reads for its lists, kept until something changes. (Reading them takes a moment, and
/// the page is drawn again each time you point at something.)
final class FarDays {
    private struct Key: Equatable {
        let days: DateInterval
        let read: Date?
        let own: [ManualTask]
        let config: Config
    }
    private var key: Key?
    private var found: [DeadlineGroup]?

    /// Nil when they were read with everything else.
    @MainActor func groups(_ days: DateInterval, engine: SyncEngine, store: ConfigStore) -> [DeadlineGroup]? {
        let now = Key(days: days, read: engine.lastSync, own: engine.manualTasks, config: store.config)
        if now != key {
            key = now
            found = engine.further(days)
        }
        return found
    }
}

struct CalendarPane: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var engine: SyncEngine
    let groups: [DeadlineGroup]
    /// Whether where a task came from is switched on for this page.
    let isShown: (DeadlineGroup) -> Bool
    @Binding var selection: DeadlineGroup?
    /// The week or month around this day is showing.
    @Binding var day: Date
    @State private var mode: CalMode = .week
    @State private var far = FarDays()

    var body: some View {
        let cal = store.calendar
        let fmt = Fmt(tz: store.timeZone)
        let groups = on(days(cal), cal: cal)
        let bare = CalDays.areBare(days(cal), groups, cal: cal)
        VStack(alignment: .leading, spacing: Space.l) {
            top(cal: cal, fmt: fmt)
            // (With nothing on these days, the middle of the page says it.)
            if !bare, !engine.demo, let why = engine.problem { TroubleStrip(why: why) }
            grid(groups, cal: cal, fmt: fmt)
                .overlay { if bare { nothing } }
        }
        .padding(Space.page)
        // (For measuring only.)
        .onReceive(NotificationCenter.default.publisher(for: .listyDemoDays)) { n in
            switch n.object as? String {
            case "week": mode = .week
            case "month": mode = .month
            case "on": step(1)
            default: day = Date()
            }
        }
    }

    /// The days that are showing.
    private func days(_ cal: Calendar) -> [Date] {
        mode == .week ? CalDays.week(of: day, cal: cal) : CalDays.month(of: day, cal: cal)
    }

    /// Everything on them, also when they're further off than Listy looks for its lists.
    private func on(_ days: [Date], cal: Calendar) -> [DeadlineGroup] {
        guard let first = days.first, let last = days.last, let end = cal.date(byAdding: .day, value: 1, to: last) else { return groups }
        return far.groups(DateInterval(start: first, end: end), engine: engine, store: store)?.filter(isShown) ?? groups
    }

    @ViewBuilder private func grid(_ groups: [DeadlineGroup], cal: Calendar, fmt: Fmt) -> some View {
        if mode == .week {
            WeekGrid(days: days(cal), groups: groups, cal: cal, fmt: fmt, selection: $selection)
        } else {
            MonthGrid(month: cal.component(.month, from: day), days: days(cal), groups: groups, cal: cal, fmt: fmt,
                      selection: $selection) { d in
                day = d
                mode = .week
            }
        }
    }

    /// In the middle of days with nothing on them: that it's coming, what's in the way, or that it's a quiet week.
    @ViewBuilder private var nothing: some View {
        let why = EmptyReason.now(engine: engine, store: store)
        if why == .reading {
            WaitingLine(text: "Reading your calendars…").card(padding: Space.m).fixedSize()
        } else if why != .clear || mode == .week {
            // (An empty month speaks for itself.)
            WhyEmpty(why: why, symbol: "cup.and.saucer", title: "A quiet week")
                .frame(width: why == .clear ? 210 : 280)
                .modifier(OverDays())
                .allowsHitTesting(why != .clear)
        }
    }

    private func top(cal: Calendar, fmt: Fmt) -> some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(title(cal: cal, fmt: fmt)).font(.pageTitle).foregroundStyle(Theme.title).lineLimit(1).minimumScaleFactor(0.75).accessibilityAddTraits(.isHeader)
                if let elsewhere { Text(elsewhere).font(.caption).foregroundStyle(Theme.quiet) }
            }
            .readable()
            Spacer(minLength: Space.s)
            HStack(spacing: Space.s) {
                IconButton(symbol: "chevron.left", name: "Back", keys: "⌘←") { step(-1) }
                    .keyboardShortcut(.leftArrow, modifiers: [.command])
                // (Only when today isn't already in view.)
                if !CalDays.showsToday(day, mode: mode, cal: cal, now: Date()) {
                    Button("Today") { day = Date() }.buttonStyle(PillButtonStyle())
                }
                IconButton(symbol: "chevron.right", name: "Forward", keys: "⌘→") { step(1) }
                    .keyboardShortcut(.rightArrow, modifiers: [.command])
            }
            .modifier(RoomBar(shape: Capsule(), space: 3))
            RoomSwitch(name: "View", choices: CalMode.allCases, picked: $mode, title: \.rawValue)
                .modifier(RoomBar(shape: RoundedRectangle(cornerRadius: 11, style: .continuous), space: 5))
        }
    }

    private func title(cal: Calendar, fmt: Fmt) -> String {
        if mode == .month { return fmt.string(day, "MMMM yyyy") }
        let days = CalDays.week(of: day, cal: cal)
        guard let first = days.first, let last = days.last else { return "" }
        let sameMonth: Bool = cal.component(.month, from: first) == cal.component(.month, from: last)
        return fmt.string(first, "MMM d") + " – " + fmt.string(last, sameMonth ? "d, yyyy" : "MMM d, yyyy")
    }

    /// Where the times are, only when it isn't your Mac's own time.
    private var elsewhere: String? {
        let tz = store.timeZone
        guard tz.secondsFromGMT(for: day) != TimeZone.current.secondsFromGMT(for: day) else { return nil }
        let city = tz.identifier.components(separatedBy: "/").last ?? tz.identifier
        return "Times in " + city.replacingOccurrences(of: "_", with: " ")
    }

    private func step(_ n: Int) {
        day = store.calendar.date(byAdding: mode == .week ? .weekOfYear : .month, value: n, to: day) ?? day
    }
}

struct WeekGrid: View {
    let days: [Date]
    let groups: [DeadlineGroup]
    let cal: Calendar
    let fmt: Fmt
    @Binding var selection: DeadlineGroup?

    var body: some View {
        HStack(alignment: .top, spacing: Space.s) {
            ForEach(days, id: \.self) { day in column(day) }
        }
        .modifier(RoomBehind())
    }

    private func column(_ day: Date) -> some View {
        let today: Bool = cal.isDateInToday(day)
        let items = CalDays.things(on: day, groups, cal: cal)
        return VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.xs) {
                Text(fmt.string(day, "EEE"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(today ? Theme.ink : Theme.quiet)
                DayNumber(text: fmt.string(day, "d"), size: 15, today: today, faint: false)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xs) {
                    ForEach(items) { g in EventChip(group: g, fmt: fmt, wrap: true, begins: cal.isDate(g.start, inSameDayAs: day)) { selection = g } }
                }
            }
            .scrollIndicators(.never)
        }
        .padding(Space.s)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .card(padding: 0)
        .overlay {
            if today { RoundedRectangle(cornerRadius: Radius.l, style: .continuous).strokeBorder(Theme.ink, lineWidth: 1.5) }
        }
    }
}

/// What the words in the middle of empty days are on: something the days don't show through.
private struct OverDays: ViewModifier {
    @EnvironmentObject var store: ConfigStore

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.l, style: .continuous)
        if store.config.room != nil { content.pane(shape) } else { content.background(.regularMaterial, in: shape) }
    }
}

struct MonthGrid: View {
    let month: Int
    let days: [Date]
    let groups: [DeadlineGroup]
    let cal: Calendar
    let fmt: Fmt
    @Binding var selection: DeadlineGroup?
    /// Click a day (or the number of things that didn't fit) for its week.
    let open: (Date) -> Void

    private static let columns: [GridItem] = Array(repeating: GridItem(.flexible(), spacing: Space.xs), count: 7)

    var body: some View {
        VStack(spacing: Space.xs) {
            LazyVGrid(columns: Self.columns, spacing: Space.xs) {
                ForEach(Array(days.prefix(7)), id: \.self) { d in
                    Text(fmt.string(d, "EEE"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.quiet)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Space.s)
                }
            }
            .readable()
            GeometryReader { room in
                let tall = Self.row(in: room.size.height, weeks: days.count / 7)
                ScrollView {
                    Group {
                        if DemoSpeed.tries.contains("rows") {
                            VStack(spacing: Space.xs) {
                                ForEach(Array(stride(from: 0, to: days.count, by: 7)), id: \.self) { i in
                                    HStack(spacing: Space.xs) {
                                        ForEach(Array(days[i..<min(i + 7, days.count)]), id: \.self) { day in cell(day, tall: tall) }
                                    }
                                }
                            }
                        } else if DemoSpeed.tries.contains("byplace") {
                            LazyVGrid(columns: Self.columns, spacing: Space.xs) {
                                ForEach(Array(days.enumerated()), id: \.offset) { _, day in cell(day, tall: tall) }
                            }
                        } else {
                            LazyVGrid(columns: Self.columns, spacing: Space.xs) {
                                ForEach(days, id: \.self) { day in cell(day, tall: tall) }
                            }
                        }
                    }
                    .modifier(RoomBehind())
                    .padding(.bottom, Space.s)
                }
                .scrollIndicators(.never)
            }
        }
    }

    /// How tall a week is: a little less in a month that has six of them, so its last one isn't cut off.
    static func row(in room: CGFloat, weeks: Int) -> CGFloat {
        guard weeks > 0 else { return 104 }
        let each = (room - Space.s - Space.xs * CGFloat(weeks - 1)) / CGFloat(weeks)
        return min(104, max(76, each.rounded(.down)))
    }

    private func cell(_ day: Date, tall: CGFloat) -> some View {
        let inMonth: Bool = cal.component(.month, from: day) == month
        let today: Bool = cal.isDateInToday(day)
        let items = CalDays.things(on: day, groups, cal: cal)
        return VStack(alignment: .leading, spacing: 3) {
            Button { open(day) } label: {
                DayNumber(text: fmt.string(day, "d"), size: 12, today: today, faint: !inMonth)
            }
            .modifier(TryRow(radius: 11))
            .modifier(TryName(name: fmt.string(day, "EEE MMM d") + ", see its week"))
            if DemoSpeed.tries.contains("byplace") {
                ForEach(Array(items.prefix(3).enumerated()), id: \.offset) { _, g in EventChip(group: g, fmt: fmt, begins: cal.isDate(g.start, inSameDayAs: day)) { selection = g } }
            } else {
                ForEach(items.prefix(DemoSpeed.tries.contains("nochips") ? 0 : 3)) { g in EventChip(group: g, fmt: fmt, begins: cal.isDate(g.start, inSameDayAs: day)) { selection = g } }
            }
            if items.count > 3 {
                Button { open(day) } label: {
                    Text("+\(items.count - 3)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Theme.quiet)
                        .padding(.horizontal, Space.xs)
                        .frame(height: 18)
                }
                .modifier(TryRow(radius: Radius.s))
                .modifier(TryName(name: "\(items.count - 3) more, see its week"))
            }
            Spacer(minLength: 0)
        }
        .padding(Space.xs + 2)
        .frame(maxWidth: .infinity, minHeight: tall, alignment: .topLeading)
        .modifier(TryCard())
        .opacity(inMonth ? 1 : 0.62)
    }
}

/// A day's number; today's is on your school's color.
private struct DayNumber: View {
    let text: String
    let size: CGFloat
    let today: Bool
    let faint: Bool

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .bold).monospacedDigit())
            .foregroundStyle(today ? Theme.onAccent : (faint ? Theme.quiet : Color.primary))
            .frame(minWidth: size + 11, minHeight: size + 11)
            .background(today ? Theme.accent : Color.clear, in: Circle())
    }
}

/// One thing on the calendar, tinted in the color of where it came from. Click it for its details.
struct EventChip: View {
    @EnvironmentObject var completions: CompletionStore
    let group: DeadlineGroup
    let fmt: Fmt
    /// With its time and course on lines of their own (the week); otherwise one short line (the month).
    var wrap = false
    /// Whether this is the day it begins. (An event of several days has its time only there.)
    var begins = true
    let open: () -> Void

    private var time: String? { group.allDay || !begins ? nil : fmt.time(group.start) }

    var body: some View {
        let done: Bool = completions.isDone(group)
        if !wrap, DemoSpeed.tries.contains("flat") { flat(done) } else {
        Button(action: open) {
            Group {
                if wrap { tall(done) } else { short(done) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, wrap ? 6 : 3)
            .padding(.horizontal, wrap ? 7 : 5)
            .background(group.chipColor.opacity(0.12), in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
            .opacity(done ? 0.62 : 1)
        }
        .modifier(TryRow(radius: Radius.s))
        .modifier(TryHelp(words: from))
        .accessibilityLabel(metaLine(group.title, group.course, time))
        .accessibilityValue(done ? "Done" : "")
        }
    }

    /// (For measuring: one line of words, with its dot behind it.)
    private func flat(_ done: Bool) -> some View {
        Button(action: open) {
            Text(title)
                .font(.system(size: 11, weight: .medium)).lineLimit(1).strikethrough(done)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(EdgeInsets(top: 3, leading: 11 + Space.xs, bottom: 3, trailing: 5))
                .background(Dot().fill(group.chipColor))
                .background(group.chipColor.opacity(0.12), in: RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
                .opacity(done ? 0.62 : 1)
        }
        .modifier(TryRow(radius: Radius.s))
        .modifier(TryHelp(words: from))
        .accessibilityLabel(metaLine(group.title, group.course, time))
        .accessibilityValue(done ? "Done" : "")
    }

    /// The colored dot at the front of a line.
    private struct Dot: Shape {
        func path(in r: CGRect) -> Path { Path(ellipseIn: CGRect(x: r.minX + 5, y: r.midY - 3, width: 6, height: 6)) }
    }

    private func tall(_ done: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let time {
                HStack(spacing: Space.xs) {
                    Circle().fill(group.chipColor).frame(width: 6, height: 6)
                    Text(time).font(.system(size: 10.5, weight: .medium).monospacedDigit()).foregroundStyle(Theme.quiet)
                }
            }
            Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(3).strikethrough(done).multilineTextAlignment(.leading)
            if let c = group.course {
                Text(c).font(.system(size: 10.5, weight: .medium)).foregroundStyle(group.chipColor).lineLimit(1)
            }
        }
    }

    private func short(_ done: Bool) -> some View {
        HStack(spacing: Space.xs) {
            Circle().fill(group.chipColor).frame(width: 6, height: 6)
            Text(title).font(.system(size: 11, weight: .medium)).lineLimit(1).strikethrough(done)
        }
    }

    private var title: String {
        group.entries.count > 1 ? group.title + " (\(group.entries.count))" : group.title
    }

    /// The whole title, when, and where it came from.
    private var from: String {
        metaLine(group.title, group.course, time, group.sources.map { $0.label }.joined(separator: ", "))
    }
}

// (All of these are for measuring only: a month with something left out.)
private struct TryRow: ViewModifier {
    let radius: CGFloat
    func body(content: Content) -> some View {
        if DemoSpeed.tries.contains("plain") { content.buttonStyle(.plain) } else { content.buttonStyle(RowStyle(radius: radius)) }
    }
}

private struct TryName: ViewModifier {
    let name: String
    func body(content: Content) -> some View {
        if DemoSpeed.tries.contains("nonames") { content.accessibilityLabel(name) } else { content.instantName(name) }
    }
}

private struct TryCard: ViewModifier {
    func body(content: Content) -> some View {
        if DemoSpeed.tries.contains("nocard") { content } else { content.card(padding: 0) }
    }
}

private struct TryHelp: ViewModifier {
    let words: String
    func body(content: Content) -> some View {
        if DemoSpeed.tries.contains("nohelp") { content } else { content.help(words) }
    }
}
