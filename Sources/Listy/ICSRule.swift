import Foundation

/// How an event in a calendar file repeats: "FREQ=WEEKLY;BYDAY=MO,WE;UNTIL=20261218T155959Z".
struct ICSRule: Equatable {
    enum Every: String { case day = "DAILY", week = "WEEKLY", month = "MONTHLY", year = "YEARLY" }

    struct Day: Equatable {
        /// 2 is the second one in the month, -1 the last, and 0 all of them.
        var nth: Int
        /// 1 is Sunday.
        var weekday: Int
    }

    var every: Every
    /// Every two weeks is 2.
    var step = 1
    var count: Int?
    var until: Date?
    var days: [Day] = []
    var monthDays: [Int] = []
    /// The day a week begins with. (It matters every other week.)
    var weekStart = 2

    /// How many days there are from one turn to the next, at the most.
    private var apart: Double {
        switch every {
        case .day: return Double(step)
        case .week: return Double(7 * step)
        case .month: return Double(31 * step)
        case .year: return Double(366 * step)
        }
    }

    /// How long before `from` one can have begun that's still going on, in seconds. (Not without end: something that lasts for
    /// years and repeats every day would be on thousands of times at once.)
    func back(_ long: TimeInterval) -> TimeInterval { min(long, 60 * apart * 86_400) }

    private static let weekdays = ["SU": 1, "MO": 2, "TU": 3, "WE": 4, "TH": 5, "FR": 6, "SA": 7]

    /// Nil for a rule that says more than Listy knows. The event is only on its first date then, which is surely right.
    init?(_ text: String, tz: TimeZone) {
        var parts: [String: String] = [:]
        for part in text.trimmed.uppercased().split(separator: ";") {
            let kv = part.split(separator: "=", maxSplits: 1).map(String.init)
            guard kv.count == 2 else { return nil }
            parts[kv[0]] = kv[1]
        }
        let known: Set<String> = ["FREQ", "INTERVAL", "COUNT", "UNTIL", "BYDAY", "BYMONTHDAY", "WKST"]
        guard Set(parts.keys).isSubset(of: known), let every = Every(rawValue: parts["FREQ"] ?? "") else { return nil }
        self.every = every
        if let s = parts["INTERVAL"] {
            guard let n = Int(s), (1...1000).contains(n) else { return nil }
            step = n
        }
        if let s = parts["COUNT"] {
            guard let n = Int(s), n > 0 else { return nil }
            count = n
        }
        if let s = parts["UNTIL"] {
            let end = ICS.date(s, [:], tz)
            guard let date = end.date else { return nil }
            // (That day still counts.)
            until = end.allDay ? date.addingTimeInterval(86_399) : date
        }
        if let s = parts["WKST"] {
            guard let day = Self.weekdays[s] else { return nil }
            weekStart = day
        }
        for s in (parts["BYDAY"] ?? "").split(separator: ",") {
            let before = s.dropLast(2)
            // (No month has a sixth Monday. A calendar that says so, or that names a thousand days, was made to do harm.)
            guard let weekday = Self.weekdays[String(s.suffix(2))], let nth = before.isEmpty ? 0 : Int(before), (-5...5).contains(nth),
                  every != .year, nth == 0 || every == .month, days.count < 77 else { return nil }
            days.append(Day(nth: nth, weekday: weekday))
        }
        for s in (parts["BYMONTHDAY"] ?? "").split(separator: ",") {
            guard let day = Int(s), day != 0, (-31...31).contains(day), every == .month, days.isEmpty, monthDays.count < 62 else { return nil }
            monthDays.append(day)
        }
    }

    /// The dates it's on between `from` and `to`, when the first one is `start`. (`cal` has the event's own time zone: nine
    /// o'clock stays nine o'clock when the clocks change there.) `turns` is how many days, weeks, months or years may still be
    /// looked at for the whole calendar: nil when that isn't enough.
    func dates(start: Date, from: Date, to: Date, cal: Calendar, turns: inout Int) -> [Date]? {
        let last = min(to, until ?? to)
        let at = cal.dateComponents([.hour, .minute, .second], from: start)
        let first = cal.startOfDay(for: start)
        // (The ones from long ago are skipped, unless they have to be counted.)
        var n = count == nil ? max(0, Int(from.timeIntervalSince(start) / 86_400 / apart) - 2) : 0
        var found: [Date] = []
        var counted = 0
        for _ in 0..<20_000 {
            guard turns > 0 else { return nil }
            turns -= 1
            guard let now = turn(n, first: first, cal: cal), now.begins <= last else { return found }
            n += 1
            let dates = now.days.compactMap { cal.date(bySettingHour: at.hour ?? 0, minute: at.minute ?? 0, second: at.second ?? 0, of: $0) }
            for d in Set(dates).sorted() where d >= start {
                counted += 1
                if d > last || counted > count ?? .max { return found }
                if d >= from { found.append(d) }
            }
        }
        return nil
    }

    /// The days it's on in its n-th day, week, month or year, and when that begins.
    private func turn(_ n: Int, first: Date, cal: Calendar) -> (begins: Date, days: [Date])? {
        func day(_ n: Int, after d: Date) -> Date? { cal.date(byAdding: .day, value: n, to: d) }
        let weekday = cal.component(.weekday, from: first)
        switch every {
        case .day:
            guard let d = day(n * step, after: first) else { return nil }
            let isOn = days.isEmpty || days.contains { $0.weekday == cal.component(.weekday, from: d) }
            return (d, isOn ? [d] : [])
        case .week:
            func into(_ weekday: Int) -> Int { (weekday - weekStart + 7) % 7 }
            guard let monday = day(7 * n * step - into(weekday), after: first) else { return nil }
            return (monday, (days.isEmpty ? [weekday] : days.map(\.weekday)).compactMap { day(into($0), after: monday) })
        case .month:
            guard let month = cal.dateInterval(of: .month, for: first)?.start, let begins = cal.date(byAdding: .month, value: n * step, to: month),
                  let length = cal.range(of: .day, in: .month, for: begins)?.count else { return nil }
            let opens = cal.component(.weekday, from: begins)
            var on: [Int] = monthDays.map { $0 > 0 ? $0 : length + 1 + $0 }
            for d in days {
                let all = (1...length).filter { (opens + $0 - 2) % 7 + 1 == d.weekday }
                if d.nth == 0 { on += all }
                if d.nth > 0, d.nth <= all.count { on.append(all[d.nth - 1]) }
                if d.nth < 0, -d.nth <= all.count { on.append(all[all.count + d.nth]) }
            }
            if monthDays.isEmpty && days.isEmpty { on = [cal.component(.day, from: first)] }
            // (No February 30: that month is left out.)
            return (begins, on.filter { (1...length).contains($0) }.compactMap { day($0 - 1, after: begins) })
        case .year:
            guard let d = cal.date(byAdding: .year, value: n * step, to: first) else { return nil }
            return (d, cal.component(.day, from: d) == cal.component(.day, from: first) ? [d] : [])
        }
    }
}

extension ICS {
    /// What's on between `from` and `to`, with every date of what repeats. (What's still going on counts.)
    /// A calendar made to keep Listy busy can't: after `most` turns, what repeats is only on its first date.
    static func between(_ events: [ICSEvent], from: Date, to: Date, tz: TimeZone, most: Int = 200_000) -> [ICSEvent] {
        var turns = most
        return events.flatMap { ev -> [ICSEvent] in
            guard let start = ev.start else { return [] }
            let long = max(0, (ev.end ?? start).timeIntervalSince(start))
            let once = start.addingTimeInterval(long) >= from && start <= to ? [ev] : []
            guard let rule = ev.rule else { return once }
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = ev.zone ?? tz
            let days = ev.allDay ? ev.end.flatMap { cal.dateComponents([.day], from: start, to: $0).day } : nil
            guard let dates = rule.dates(start: start, from: from.addingTimeInterval(-rule.back(long)), to: to, cal: cal, turns: &turns) else { return once }
            return dates.filter { !ev.skips.contains($0) }.map { d in
                var one = ev
                one.start = d
                if ev.end != nil { one.end = days.flatMap { cal.date(byAdding: .day, value: $0, to: d) } ?? d.addingTimeInterval(long) }
                return one
            }
        }
    }
}
