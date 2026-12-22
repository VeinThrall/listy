import SwiftUI
import AppKit

enum CalMode: String, CaseIterable, Identifiable {
    case week = "Week", month = "Month"
    var id: String { rawValue }
}

struct CalendarPane: View {
    @EnvironmentObject var store: ConfigStore
    let groups: [DeadlineGroup]
    @Binding var selection: DeadlineGroup?
    @State private var mode: CalMode = .week
    @State private var anchor = Date()

    var body: some View {
        let cal = store.calendar
        let fmt = Fmt(tz: store.timeZone)
        VStack(alignment: .leading, spacing: Space.l) {
            HStack(alignment: .center, spacing: Space.m) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(title(cal: cal, fmt: fmt)).font(.pageTitle)
                    // Only worth saying when it isn't your Mac's own time.
                    if store.timeZone.secondsFromGMT(for: anchor) != TimeZone.current.secondsFromGMT(for: anchor) {
                        Text("Times in \(store.timeZone.identifier.components(separatedBy: "/").last?.replacingOccurrences(of: "_", with: " ") ?? store.timeZone.identifier)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Picker("View", selection: $mode) {
                    ForEach(CalMode.allCases) { m in Text(m.rawValue).tag(m) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 160)
                HStack(spacing: Space.xs) {
                    Button { step(-1) } label: { Image(systemName: "chevron.left").frame(width: 22, height: 22) }
                        .keyboardShortcut(.leftArrow, modifiers: [.command])
                        .help("Back")
                    Button("Today") { anchor = Date() }
                    Button { step(1) } label: { Image(systemName: "chevron.right").frame(width: 22, height: 22) }
                        .keyboardShortcut(.rightArrow, modifiers: [.command])
                        .help("Forward")
                }
                .buttonStyle(.bordered)
            }
            if mode == .week {
                WeekGrid(days: weekDays(cal), groups: groups, cal: cal, fmt: fmt, selection: $selection)
            } else {
                let m = monthDays(cal)
                MonthGrid(month: m.month, days: m.days, groups: groups, cal: cal, fmt: fmt, selection: $selection)
            }
        }
        .padding(Space.page)
    }

    func title(cal: Calendar, fmt: Fmt) -> String {
        if mode == .month { return fmt.string(anchor, "MMMM yyyy") }
        let days = weekDays(cal)
        guard let first = days.first, let last = days.last else { return "" }
        return fmt.string(first, "MMM d") + " – " + fmt.string(last, "MMM d, yyyy")
    }

    func step(_ n: Int) {
        anchor = store.calendar.date(byAdding: mode == .week ? .weekOfYear : .month, value: n, to: anchor) ?? anchor
    }

    func weekDays(_ cal: Calendar) -> [Date] {
        let start = cal.dateInterval(of: .weekOfYear, for: anchor)?.start ?? cal.startOfDay(for: anchor)
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
    }

    func monthDays(_ cal: Calendar) -> (month: Int, days: [Date]) {
        let monthStart = cal.dateInterval(of: .month, for: anchor)?.start ?? cal.startOfDay(for: anchor)
        let gridStart = cal.dateInterval(of: .weekOfYear, for: monthStart)?.start ?? monthStart
        let days = (0..<42).compactMap { cal.date(byAdding: .day, value: $0, to: gridStart) }
        return (cal.component(.month, from: monthStart), days)
    }
}

struct WeekGrid: View {
    @EnvironmentObject var store: ConfigStore
    let days: [Date]
    let groups: [DeadlineGroup]
    let cal: Calendar
    let fmt: Fmt
    @Binding var selection: DeadlineGroup?

    var body: some View {
        HStack(alignment: .top, spacing: Space.s) {
            ForEach(days, id: \.self) { day in
                let isToday = cal.isDateInToday(day)
                VStack(alignment: .leading, spacing: Space.s) {
                    HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                        Text(fmt.string(day, "EEE").uppercased())
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(isToday ? Theme.green : Color.secondary)
                        Text(fmt.string(day, "d"))
                            .font(.rounded(15, .bold))
                            .foregroundStyle(isToday ? Color.white : Color.primary)
                            .frame(minWidth: 26, minHeight: 26)
                            .background(isToday ? Theme.green : Color.clear, in: Circle())
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            ForEach(groups.filter { $0.occurs(on: day, cal: cal) }) { g in
                                EventChip(group: g, fmt: fmt, wrap: true)
                                    .onTapGesture { selection = g }
                            }
                        }
                    }
                }
                .padding(Space.s)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(isToday ? Theme.mint : Color.clear, in: RoundedRectangle(cornerRadius: Radius.m, style: .continuous))
                .card(padding: Space.xs)
            }
        }
    }
}

struct MonthGrid: View {
    @EnvironmentObject var store: ConfigStore
    let month: Int
    let days: [Date]
    let groups: [DeadlineGroup]
    let cal: Calendar
    let fmt: Fmt
    @Binding var selection: DeadlineGroup?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: Space.xs), count: 7)

    var body: some View {
        VStack(spacing: Space.xs) {
            LazyVGrid(columns: columns, spacing: Space.xs) {
                ForEach(Array(days.prefix(7)), id: \.self) { d in
                    Text(fmt.string(d, "EEE").uppercased())
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Space.s)
                }
            }
            LazyVGrid(columns: columns, spacing: Space.xs) {
                ForEach(days, id: \.self) { day in
                    let inMonth = cal.component(.month, from: day) == month
                    let isToday = cal.isDateInToday(day)
                    let items = groups.filter { $0.occurs(on: day, cal: cal) }
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(fmt.string(day, "d"))
                            .font(.rounded(12, .bold))
                            .frame(minWidth: 22, minHeight: 22)
                            .background(isToday ? Theme.green : Color.clear, in: Circle())
                            .foregroundStyle(isToday ? Color.white : (inMonth ? Color.primary : Color.secondary))
                        ForEach(items.prefix(3)) { g in
                            EventChip(group: g, fmt: fmt).onTapGesture { selection = g }
                        }
                        if items.count > 3 {
                            Text("+\(items.count - 3) more").font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
                    .card(padding: Space.s)
                    .opacity(inMonth ? 1 : 0.55)
                }
            }
        }
    }
}

struct EventChip: View {
    @EnvironmentObject var completions: CompletionStore
    let group: DeadlineGroup
    let fmt: Fmt
    var wrap = false

    var body: some View {
        // Turned in at school, or done in Listy: crossed out either way.
        let done = completions.isDone(group)
        HStack(alignment: .top, spacing: Space.xs + 1) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(group.chipColor)
                .frame(width: 3)
            if wrap {
                VStack(alignment: .leading, spacing: 1) {
                    if !group.allDay {
                        Text(fmt.time(group.start)).font(.rounded(10, .semibold)).foregroundStyle(.secondary)
                    }
                    Text(titleLine)
                        .font(.rounded(11.5, .semibold))
                        .lineLimit(3)
                        .strikethrough(done)
                    if let c = group.course {
                        Text(c).font(.rounded(10, .medium)).foregroundStyle(group.chipColor).liftInDark(0.25).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(label)
                    .font(.caption)
                    .lineLimit(1)
                    .strikethrough(done)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, wrap ? 5 : 3)
        .padding(.horizontal, Space.xs + 1)
        .background(group.chipColor.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
        .opacity(done ? 0.55 : 1)
        .contentShape(Rectangle())
        .help(helpText)
        .accessibilityValue(done ? "Done" : "")
    }

    var helpText: String {
        let names: String = group.sources.map { $0.label }.joined(separator: ", ")
        return group.title + " (" + names + ")"
    }

    var titleLine: String {
        group.entries.count > 1 ? group.title + " (\(group.entries.count))" : group.title
    }

    var label: String {
        var s = group.allDay ? "" : fmt.time(group.start) + " "
        if let c = group.course { s += c + " · " }
        s += group.title
        if group.entries.count > 1 { s += " (\(group.entries.count))" }
        return s
    }
}
