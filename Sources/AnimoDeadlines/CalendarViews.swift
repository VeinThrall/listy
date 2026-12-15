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
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Text(title(cal: cal, fmt: fmt)).font(.title2.bold())
                Spacer()
                Picker("View", selection: $mode) {
                    ForEach(CalMode.allCases) { m in Text(m.rawValue).tag(m) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 170)
                Button { step(-1) } label: { Image(systemName: "chevron.left") }
                    .keyboardShortcut(.leftArrow, modifiers: [.command])
                Button("Today") { anchor = Date() }
                Button { step(1) } label: { Image(systemName: "chevron.right") }
                    .keyboardShortcut(.rightArrow, modifiers: [.command])
            }
            Text("Times shown in \(store.timeZone.identifier)").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .surface()
            .clipShape(RoundedRectangle(cornerRadius: 8))
            if mode == .week {
                WeekGrid(days: weekDays(cal), groups: groups, cal: cal, fmt: fmt, selection: $selection)
            } else {
                let m = monthDays(cal)
                MonthGrid(month: m.month, days: m.days, groups: groups, cal: cal, fmt: fmt, selection: $selection)
            }
        }
        .padding(20)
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
        HStack(alignment: .top, spacing: 1) {
            ForEach(days, id: \.self) { day in
                let isToday = cal.isDateInToday(day)
                VStack(alignment: .leading, spacing: 6) {
                    Text(fmt.string(day, "EEE d"))
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(isToday ? Theme.green : Color.clear)
                        .foregroundStyle(isToday ? Color.white : Color.primary)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(groups.filter { $0.occurs(on: day, cal: cal) }) { g in
                                EventChip(group: g, fmt: fmt, wrap: true)
                                    .onTapGesture { selection = g }
                            }
                        }
                    }
                }
                .padding(6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .surface()
            }
        }
        .background(store.config.backgroundID == "none" ? Color(nsColor: .separatorColor) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 8))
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

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 1), count: 7)

    var body: some View {
        VStack(spacing: 1) {
            LazyVGrid(columns: columns, spacing: 1) {
                ForEach(Array(days.prefix(7)), id: \.self) { d in
                    Text(fmt.string(d, "EEE"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(4)
                        .surface()
                }
            }
            LazyVGrid(columns: columns, spacing: 1) {
                ForEach(days, id: \.self) { day in
                    let inMonth = cal.component(.month, from: day) == month
                    let isToday = cal.isDateInToday(day)
                    let items = groups.filter { $0.occurs(on: day, cal: cal) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(fmt.string(day, "d"))
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 4)
                            .background(isToday ? Theme.green : Color.clear)
                            .foregroundStyle(isToday ? Color.white : (inMonth ? Color.primary : Color.secondary))
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                        ForEach(items.prefix(3)) { g in
                            EventChip(group: g, fmt: fmt).onTapGesture { selection = g }
                        }
                        if items.count > 3 {
                            Text("+\(items.count - 3) more").font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(4)
                    .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
                    .surface()
                    .opacity(inMonth ? 1 : 0.65)
                }
            }
        }
        .background(store.config.backgroundID == "none" ? Color(nsColor: .separatorColor) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

struct EventChip: View {
    let group: DeadlineGroup
    let fmt: Fmt
    var wrap = false

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            RoundedRectangle(cornerRadius: 1)
                .fill(group.chipColor)
                .frame(width: 3)
            Text(label)
                .font(.caption)
                .lineLimit(wrap ? 3 : 1)
                .strikethrough(group.done)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 2)
        .padding(.trailing, 4)
        .background(group.chipColor.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .contentShape(Rectangle())
        .help(helpText)
    }

    var helpText: String {
        let names: String = group.sources.map { $0.label }.joined(separator: ", ")
        return group.title + " (" + names + ")"
    }

    var label: String {
        var s = group.allDay ? "" : fmt.time(group.start) + " "
        if let c = group.course { s += c + " · " }
        s += group.title
        if group.entries.count > 1 { s += " (\(group.entries.count))" }
        return s
    }
}
