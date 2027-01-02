import Foundation

// MARK: - Repeating tasks

enum RepeatRule: String, Codable, CaseIterable, Identifiable {
    case daily, weekly, biweekly, monthly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .daily: return "Daily"
        case .weekly: return "Weekly"
        case .biweekly: return "Every 2 weeks"
        case .monthly: return "Monthly"
        }
    }

    var short: String {
        switch self {
        case .daily: return "Daily"
        case .weekly: return "Weekly"
        case .biweekly: return "2 weeks"
        case .monthly: return "Monthly"
        }
    }

    /// How many of the dates after `start` are surely before `day`. (A few too few is fine: it's for skipping old ones.)
    func dates(from start: Date, to day: Date) -> Int {
        let days = day.timeIntervalSince(start) / 86_400
        let each: Double
        switch self {
        case .daily: each = 1
        case .weekly: each = 7
        case .biweekly: each = 14
        case .monthly: each = 31
        }
        return max(0, Int(days / each) - 2)
    }

    /// The first date after `now`.
    func next(after now: Date, from start: Date, cal: Calendar) -> Date? {
        var n = dates(from: start, to: now)
        while let d = occurrence(n, from: start, cal: cal) {
            if d > now { return d }
            n += 1
        }
        return nil
    }

    /// The n-th date of the series, counted from the first one. Monthly keeps the same day of the month,
    /// using the month's last day when it's shorter (Jan 31 → Feb 28).
    func occurrence(_ n: Int, from start: Date, cal: Calendar) -> Date? {
        switch self {
        case .daily: return cal.date(byAdding: .day, value: n, to: start)
        case .weekly: return cal.date(byAdding: .day, value: 7 * n, to: start)
        case .biweekly: return cal.date(byAdding: .day, value: 14 * n, to: start)
        case .monthly: return cal.date(byAdding: .month, value: n, to: start)
        }
    }
}

// MARK: - Quick add

/// What Quick add understood from a line like "FDNACCT quiz fri 3pm".
struct QuickParse: Equatable {
    var title: String
    var course: String?
    var stationID: String?
    var stationName: String?
    var due: Date
    var repeatRule: RepeatRule?
    /// Whether it said anything about when. (If not, `due` is tonight.)
    var saysWhen = false
}

/// Reads a task typed the way you'd say it. Mirrors the parser in the preview, which has tests for these examples:
///   "FDNACCT quiz fri 3pm"                    → Quiz · FDNACCT · Fri 3:00 PM
///   "fdnecon reading log every friday 11:59pm" → Reading log · FDNECON · weekly from Fri
///   "Midterm review dec 18 at 9am"            → Midterm review · Exam station · Dec 18 9:00 AM
///   "Pay org fee 12/20"                       → Pay org fee · Dec 20 11:59 PM
///   "Call mom 9am" (said at 1 PM)             → tomorrow 9:00 AM
///   "Call mom at 8" (said at 1 PM)            → tonight 8:00 PM
///   "FDNACCT class fri 1-3pm"                 → Class · FDNACCT · Fri 1:00 PM
///   "Pay org fee on the 15th"                 → Pay org fee · the next 15th there is
/// Days of the week mean the next one, counting today; "next fri" skips today. No time means 11:59 PM.
enum QuickAdd {
    static let days: [String: Int] = ["sun": 1, "sunday": 1, "mon": 2, "monday": 2, "tue": 3, "tues": 3, "tuesday": 3,
                                      "wed": 4, "weds": 4, "wednesday": 4, "thu": 5, "thur": 5, "thurs": 5, "thursday": 5,
                                      "fri": 6, "friday": 6, "sat": 7, "saturday": 7]
    static let months: [String: Int] = ["jan": 1, "january": 1, "feb": 2, "february": 2, "mar": 3, "march": 3, "apr": 4, "april": 4,
                                        "may": 5, "jun": 6, "june": 6, "jul": 7, "july": 7, "aug": 8, "august": 8, "sep": 9, "sept": 9,
                                        "september": 9, "oct": 10, "october": 10, "nov": 11, "november": 11, "dec": 12, "december": 12]

    static func parse(_ text: String, now: Date, cal: Calendar, stations: [StationDef], courses: [String]) -> QuickParse {
        let raw = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let low = raw.map(clean)
        var used = Array(repeating: false, count: raw.count)
        let today = cal.startOfDay(for: now)
        let nowMin = (cal.component(.hour, from: now)) * 60 + cal.component(.minute, from: now)
        var date: Date?
        var time: Int?
        // "At 8" can be in the morning or in the evening.
        var eitherHalf = false
        var course: String?
        var rule: RepeatRule?
        var explicitDay = false
        var saidToday = false
        var tonight = false
        // When the day came from its name: which one, and where it was in the line.
        var weekday: Int?
        var weekdayAt = 0
        var nextWeek = false
        let knownCourse = courses.first { low.contains($0.lowercased()) }
        // In a line that's all in capitals, a word in capitals says nothing.
        let shouting = !text.contains { $0.isLowercase } && raw.filter { $0.contains { $0.isLetter } }.count > 1

        func w(_ i: Int) -> String? { i >= 0 && i < low.count ? low[i] : nil }
        func take(_ idx: Int...) { for i in idx where i >= 0 && i < used.count { used[i] = true } }
        func addDays(_ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: today) ?? today }
        func nextWeekday(_ target: Int, strictlyAfter: Bool) -> Date {
            for i in 0..<8 {
                let d = addDays(i)
                if cal.component(.weekday, from: d) == target && !(strictlyAfter && i == 0) { return d }
            }
            return addDays(7)
        }
        func make(_ y: Int, _ m: Int, _ d: Int) -> Date? {
            var c = DateComponents()
            c.year = y; c.month = m; c.day = d
            guard let made = cal.date(from: c), cal.component(.month, from: made) == m, cal.component(.day, from: made) == d else { return nil }
            return made
        }
        /// The next one there is, or the one in the year that was said.
        func dayMonth(_ m: Int, _ d: Int, year: Int? = nil) -> Date? {
            if let year { return make(year, m, d) }
            // (This year or the next. February 29 isn't in every one.)
            let y = cal.component(.year, from: today)
            return [y, y + 1].compactMap { make($0, m, d) }.first { $0 >= today }
        }
        /// The first day that's said counts. A date says more than the name of a day, though ("fri jan 15").
        func setDate(_ d: Date, exact: Bool = false) {
            guard date == nil || (exact && weekday != nil) else { return }
            if let weekday, cal.component(.weekday, from: d) != weekday { used[weekdayAt] = false }
            date = d
            weekday = nil
        }
        /// A year after a date, like in "jan 5 2028".
        func year(_ i: Int) -> Int? {
            guard let t = w(i), t.count == 4, let y = Int(t), (2020...2100).contains(y) else { return nil }
            return y
        }
        /// "Quiz 3 jan 15" is quiz 3 on January 15, not a quiz on January 3.
        func numbersWhat(_ i: Int, month m: Int) -> Bool {
            guard i > 0, !used[i - 1], low[i - 1].last?.isLetter == true, !["on", "by", "due", "at", "before", "until"].contains(low[i - 1]),
                  low[i].allSatisfy({ $0.isNumber }), let after = w(i + 2), let d = ordinal(after), dayMonth(m, d) != nil else { return false }
            return !["am", "pm"].contains((w(i + 3) ?? "").replacingOccurrences(of: ".", with: ""))
        }
        /// Whether the line doesn't go on with what a number counts: "at 8 tomorrow" is a time, "at 3 examples" isn't.
        func standsAlone(_ i: Int) -> Bool {
            guard let next = w(i + 1) else { return true }
            if let end = raw[i].last, ",.;!?)".contains(end) { return true }
            if days[next] != nil || (months[next] != nil && w(i + 2).flatMap(ordinal) != nil) || timeOf(next, next: w(i + 2)) != nil || courses.contains(where: { $0.lowercased() == next }) { return true }
            return ["", "-", "–", "—", "today", "tonight", "tdy", "tomorrow", "tmr", "tmrw", "tom", "every", "daily", "weekly", "biweekly", "monthly",
                    "next", "this", "on", "by", "due", "at", "in", "for", "with", "w/", "about"].contains(next)
        }
        /// "On the 15th", "by the 3rd": that day of the month. ("On the 3rd floor" isn't.)
        func dayNumber(_ i: Int) -> Int? {
            guard let t = w(i), t.last?.isLetter == true, let d = ordinal(t), (1...31).contains(d), standsAlone(i) else { return nil }
            let before = w(w(i - 1) == "the" ? i - 2 : i - 1) ?? ""
            return ["on", "by", "due"].contains(before) || days[before] != nil ? d : nil
        }
        /// The next day there is with this number.
        func nextDay(_ d: Int) -> Date? {
            let y = cal.component(.year, from: today), m = cal.component(.month, from: today)
            return (0...12).lazy.compactMap { make(y + (m - 1 + $0) / 12, (m - 1 + $0) % 12 + 1, d) }.first { $0 >= today }
        }
        /// What can follow an hour: "8 o'clock", "8 sharp".
        func exactly(_ i: Int) -> Bool { ["o'clock", "o’clock", "sharp"].contains(w(i) ?? "") }
        /// "At 8", "by 5", "@ 8".
        func bareHour(_ i: Int) -> Int? {
            guard low[i].count <= 2, low[i].allSatisfy({ $0.isASCII && $0.isNumber }), let h = Int(low[i]), (1...12).contains(h) else { return nil }
            let at = raw[i].hasPrefix("@") || (i > 0 && !used[i - 1] && (["at", "by"].contains(low[i - 1]) || raw[i - 1] == "@"))
            return at && (standsAlone(i) || exactly(i + 1)) ? timeOf("\(h):00", next: nil)?.minutes : nil
        }
        /// "1-3pm", "1 to 3 pm", "10:30 – 12:00": when it begins, and how many words say so.
        func span(_ i: Int) -> (minutes: Int, words: Int, either: Bool)? {
            func from(_ word: String, to last: String, next: String?, words: Int) -> (minutes: Int, words: Int, either: Bool)? {
                guard let end = timeOf(last, next: next), let start = Self.start(of: word, until: end.minutes, said: last) else { return nil }
                let said = Self.says24(word) || Self.says24(last) || (word + last).contains { $0.isLetter } || end.words == 2
                return (start, words + end.words, !said)
            }
            let parts = low[i].split(whereSeparator: { "-–—".contains($0) }).map(String.init)
            if parts.count == 2 { return from(parts[0], to: parts[1], next: w(i + 1), words: 0) }
            let half = ["am", "pm"].contains((w(i + 1) ?? "").replacingOccurrences(of: ".", with: "")) ? 1 : 0
            guard let word = w(i + half + 1), ["-", "–", "—", "to", "until", "till"].contains(word), let last = w(i + half + 2) else { return nil }
            // ("Chapter 2 - 3pm" is chapter 2, at 3.)
            guard half == 1 || timeOf(low[i], next: nil) != nil || i == 0 || used[i - 1] || ["at", "by", "from"].contains(low[i - 1]) else { return nil }
            return from(low[i] + (half == 1 ? low[i + 1] : ""), to: last, next: w(i + half + 3), words: half + 2)
        }

        /// Whether the line says further on which day it's due by, so the day at `i` is about something else ("Review monday
        /// lecture by friday").
        func dueLater(_ i: Int) -> Bool {
            guard i + 2 < low.count, !["by", "due"].contains(w(i - 1) ?? "") else { return false }
            for j in (i + 1)..<(low.count - 1) where ["by", "due"].contains(low[j]) {
                if [j + 1, j + 2, j + 3].contains(where: { dayNumber($0) != nil }) { return true }
                var next = low[j + 1]
                if j + 2 < low.count, ["on", "by", "this", "next"].contains(next) { next = low[j + 2] }
                if days[next] != nil || months[next] != nil { return true }
                if ["today", "tonight", "tomorrow", "tmr", "tmrw"].contains(next) { return true }
                if next.contains("/"), next.first?.isNumber == true { return true }
            }
            return false
        }

        /// "Tom" is a friend when the line says which day further on ("Call Tom friday"), and tomorrow when it doesn't.
        func isAName(_ i: Int) -> Bool {
            low[i] == "tom" && low.indices.contains { j in
                j > i && (days[low[j]] != nil || ["today", "tonight", "tdy", "tomorrow", "tmr", "tmrw"].contains(low[j])
                    || (months[low[j]] != nil && [w(j - 1), w(j + 1)].contains { $0.flatMap(ordinal) != nil }))
            }
        }

        var i = 0
        while i < raw.count {
            defer { i += 1 }
            if used[i] { continue }
            let t = low[i], n1 = w(i + 1), n2 = w(i + 2)

            // Repeats
            if t == "daily" || (t == "every" && (n1 == "day" || n1 == "night")) { rule = .daily; take(i); if t == "every" { take(i + 1) }; continue }
            if t == "weekly" || (t == "every" && n1 == "week") { rule = .weekly; take(i); if t == "every" { take(i + 1) }; continue }
            if t == "biweekly" || t == "fortnightly" || (t == "every" && ["2", "two", "other"].contains(n1 ?? "") && (n2 ?? "").hasPrefix("week")) {
                rule = .biweekly; take(i); if t == "every" { take(i + 1, i + 2) }; continue
            }
            if t == "monthly" || (t == "every" && n1 == "month") { rule = .monthly; take(i); if t == "every" { take(i + 1) }; continue }
            if t == "every", let n1, let wd = days[n1], date == nil {
                rule = .weekly; setDate(nextWeekday(wd, strictlyAfter: false)); weekday = wd; weekdayAt = i + 1
                explicitDay = true; take(i, i + 1); continue
            }
            if t == "every", n1 == "other", let n2, let wd = days[n2], date == nil {
                rule = .biweekly; setDate(nextWeekday(wd, strictlyAfter: false)); weekday = wd; weekdayAt = i + 2
                explicitDay = true; take(i, i + 1, i + 2); continue
            }

            // Relative days
            if ["today", "tonight", "tdy"].contains(t) {
                setDate(today); saidToday = true
                if t == "tonight" { tonight = true }
                take(i); continue
            }
            if ["tomorrow", "tmr", "tmrw", "tom"].contains(t), !isAName(i) { setDate(addDays(1)); explicitDay = true; take(i); continue }
            if t == "next" && n1 == "week" {
                nextWeek = true
                if date == nil { setDate(addDays(7)) }
                explicitDay = true; take(i, i + 1); continue
            }
            if t == "next", let n1, let wd = days[n1] { setDate(nextWeekday(wd, strictlyAfter: true)); explicitDay = true; take(i, i + 1); continue }
            if let wd = days[t] {
                if let date {
                    if nextWeek && weekday == nil {
                        weekday = wd
                        weekdayAt = i
                    } else if cal.component(.weekday, from: date) != wd {
                        continue // Another day: it's part of what there is to do.
                    }
                } else {
                    if dueLater(i) { continue }
                    setDate(nextWeekday(wd, strictlyAfter: false))
                    weekday = wd
                    weekdayAt = i
                }
                explicitDay = true; take(i)
                if w(i - 1) == "on" && !used[i - 1] { take(i - 1) }
                continue
            }
            if t == "in", let n1, let k = Int(n1), (0...1000).contains(k), let n2, ["day", "days", "week", "weeks"].contains(n2) {
                setDate(addDays(k * (n2.hasPrefix("week") ? 7 : 1))); explicitDay = true; take(i, i + 1, i + 2); continue
            }

            // "dec 18", "18 dec", "12/18", "1/5/2027", "2027-01-05"
            if let m = months[t], let n1, let d = ordinal(n1), let found = dayMonth(m, d, year: year(i + 2)) {
                setDate(found, exact: true); explicitDay = true; take(i, i + 1); if year(i + 2) != nil { take(i + 2) }; continue
            }
            // ("At 9 dec 18" is at 9, on December 18.)
            let hourFirst = w(i - 1) == "at" && n2.flatMap(ordinal) != nil
            if let d = ordinal(t), let n1, let m = months[n1], !hourFirst, !numbersWhat(i, month: m), let found = dayMonth(m, d, year: year(i + 2)) {
                setDate(found, exact: true); explicitDay = true; take(i, i + 1); if year(i + 2) != nil { take(i + 2) }; continue
            }
            if let d = ordinal(t), t.last?.isLetter == true, n1 == "of", let n2, let m = months[n2], let found = dayMonth(m, d, year: year(i + 3)) {
                setDate(found, exact: true); explicitDay = true; take(i, i + 1, i + 2); if year(i + 3) != nil { take(i + 3) }
                if w(i - 1) == "the" { take(i - 1) }
                continue
            }
            if let d = dayNumber(i), date == nil || weekday != nil, let found = nextDay(d) {
                setDate(found, exact: true); explicitDay = true; take(i); if w(i - 1) == "the" { take(i - 1) }; continue
            }
            let slash = t.split(separator: "/"), dash = t.split(separator: "-")
            if slash.count == 3, slash[2].count == 4, let m = Int(slash[0]), let d = Int(slash[1]), let y = Int(slash[2]), let found = make(y, m, d) {
                setDate(found, exact: true); explicitDay = true; take(i); continue
            }
            if dash.count == 3, dash[0].count == 4, let y = Int(dash[0]), let m = Int(dash[1]), let d = Int(dash[2]), let found = make(y, m, d) {
                setDate(found, exact: true); explicitDay = true; take(i); continue
            }
            if slash.count == 2, let m = Int(slash[0]), let d = Int(slash[1]), let found = dayMonth(m, d) { setDate(found, exact: true); explicitDay = true; take(i); continue }

            // Times
            if time == nil, let both = span(i) {
                time = both.minutes
                eitherHalf = both.either
                for j in i..<(i + both.words) { take(j) }
                if let p = w(i - 1), ["at", "by", "from"].contains(p) { take(i - 1) }
                continue
            }
            if time == nil, let hour = bareHour(i) {
                time = hour
                eitherHalf = true
                take(i); if exactly(i + 1) { take(i + 1) }
                if i > 0, ["at", "by", ""].contains(low[i - 1]) { take(i - 1) }
                continue
            }
            if let tm = timeOf(t, next: n1) {
                if time == nil {
                    time = tm.minutes
                    eitherHalf = tm.words == 1 && !t.hasPrefix("0") && !t.contains { $0.isLetter }
                }
                take(i); if tm.words == 2 { take(i + 1) }
                if let p = w(i - 1), (p == "at" || p == "by"), !used[i - 1] { take(i - 1) }
                continue
            }

            // Course codes: one you already have, or a code like NSTP101 or FDNACCT typed in capitals
            let bare = raw[i].trimmingCharacters(in: CharacterSet(charactersIn: ",.;"))
            if course == nil {
                if let known = courses.first(where: { $0.lowercased() == t }) { course = known; take(i); continue }
                // ("MIDTERM FDNACCT" is a midterm for FDNACCT.)
                let code = isCourseLike(bare) && !(shouting && bare.last?.isLetter == true) && !namesStation(bare, stations)
                if knownCourse == nil, code { course = bare.uppercased(); take(i); continue }
            }
        }

        // Filler words left hanging next to what was taken
        // (From the end, so both go in "due by friday".)
        for j in raw.indices.reversed() where !used[j] {
            let last = j == raw.count - 1
            guard last || used[j + 1] else { continue }
            let mark = raw[j].allSatisfy { "@-–—|:,;.".contains($0) }
            if mark || ["due", "by", "at", "on"].contains(low[j]) || (low[j] == "this" && !last) { used[j] = true }
        }
        let rest = raw.indices.filter { !used[$0] }.map { raw[$0] }.joined(separator: " ").trimmingCharacters(in: .whitespaces)

        // Station from the words that are left: its name (or plural), or one of its words
        let words = " " + rest.lowercased() + " "
        var station: StationDef?
        for s in stations where !s.catchAll {
            let nm = s.name.lowercased()
            let hay = Stations.heard(words, for: nm)
            if !nm.isEmpty && (hay.contains(" \(nm) ") || hay.contains(" \(nm)s ") || hay.contains(" \(nm)zes ")) { station = s; break }
            if s.keywords.contains(where: { Stations.says($0, in: words) }) { station = s; break }
        }

        var title = rest.isEmpty ? (station?.name ?? "") : rest
        if let f = title.first { title = f.uppercased() + title.dropFirst() }

        var minutes = time ?? (tonight ? 21 * 60 : 23 * 60 + 59)
        if eitherHalf, minutes <= 12 * 60 {
            // "Tonight at 8" is in the evening. So is "at 8", said in the afternoon, when it's about today. (12 is noon.)
            let evening = minutes + 12 * 60, soon = (date == nil && rule == nil) || (saidToday && date == today)
            if tonight || (soon && minutes < 12 * 60 && minutes <= nowMin && evening > nowMin) { minutes = min(evening, 23 * 60 + 59) }
        }
        if nextWeek, let weekday {
            // "fri next week": that day in the week that starts next Monday.
            date = cal.date(byAdding: .day, value: (weekday + 5) % 7, to: nextWeekday(2, strictlyAfter: true))
        }
        var day = date ?? (minutes > nowMin ? today : addDays(1))
        // "Friday 9am", said on a Friday afternoon, is the next one.
        if weekday != nil, !nextWeek, cal.isDate(day, inSameDayAs: today), minutes <= nowMin { day = addDays(7) }
        // A time that has already passed today, with no day given, means tomorrow.
        if date != nil && cal.isDate(day, inSameDayAs: today) && minutes <= nowMin && !saidToday && !explicitDay {
            day = addDays(1)
        }
        let due = cal.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) ?? day
        return QuickParse(title: title, course: course, stationID: station?.id, stationName: station?.name, due: due, repeatRule: rule,
                          saysWhen: date != nil || time != nil || tonight || rule != nil)
    }

    /// "Read chapter 4, no due date" → ("Read chapter 4", true). Also understands "no deadline" and "anytime".
    static func splitUndated(_ text: String) -> (text: String, undated: Bool) {
        let lower = text.lowercased()
        let phrases = ["no due date", "no deadline", "anytime"]
        guard phrases.contains(where: { lower.contains($0) }) else { return (text, false) }
        var t = text
        for p in phrases { t = t.replacingOccurrences(of: p, with: "", options: .caseInsensitive) }
        t = t.replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,-–"))
        return (t, true)
    }

    static func clean(_ s: String) -> String {
        s.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "@,.;!?()"))
    }

    static func ordinal(_ s: String) -> Int? {
        let digits = s.prefix { $0.isNumber }
        guard !digits.isEmpty, digits.count <= 2 else { return nil }
        let rest = s.dropFirst(digits.count)
        guard rest.isEmpty || ["st", "nd", "rd", "th"].contains(String(rest)) else { return nil }
        return Int(digits)
    }

    /// When "1" or "10:30" is, in something that goes on `until` then: "1-3pm" starts in the afternoon, "11-1pm" in the morning.
    static func start(of word: String, until end: Int, said last: String) -> Int? {
        if word.contains(where: { $0.isLetter }) { return timeOf(word, next: nil)?.minutes }
        if !word.contains(":"), (Int(word) ?? 0) > 12 { return nil }
        guard let plain = timeOf(word.contains(":") ? word : word + ":00", next: nil)?.minutes else { return nil }
        if says24(word) || says24(last) { return plain }
        let end = end == 0 ? 24 * 60 : end, early = plain % (12 * 60)
        return [early + 12 * 60, early].first { $0 < end }
    }

    /// "09:00" and "15:00" leave no doubt about morning or afternoon.
    private static func says24(_ s: String) -> Bool { s.hasPrefix("0") || (Int(s.prefix { $0.isNumber }) ?? 0) > 12 }

    /// "3pm", "3:30pm", "3 pm", "3:30 p.m.", "3p", "15:00", "noon", "midnight".
    static func timeOf(_ word: String, next: String?) -> (minutes: Int, words: Int)? {
        // (The last dot is gone already.)
        func dotless(_ s: String) -> String {
            for m in ["a", "p"] where s.hasSuffix(m + ".m") || s.hasSuffix(m + ".m.") {
                return s.replacingOccurrences(of: ".", with: "")
            }
            return s
        }
        let t = dotless(word), next = next.map(dotless)
        if t == "noon" { return (12 * 60, 1) }
        if t == "midnight" || t == "eod" { return (23 * 60 + 59, 1) }
        func hm(_ s: Substring) -> (Int, Int)? {
            let parts = s.split(separator: ":", omittingEmptySubsequences: false)
            guard let h = Int(parts[0]), h >= 0, parts.count <= 2 else { return nil }
            let m = parts.count == 2 ? Int(parts[1]) : 0
            guard let m, m >= 0, m < 60, parts.count == 1 || parts[1].count == 2 else { return nil }
            return (h, m)
        }
        // (Not "3a": that's far more often a part of something, like "Lab 3A".)
        for suffix in ["am", "pm", "p"] where t.hasSuffix(suffix) {
            let body = t.dropLast(suffix.count)
            if let v = hm(body), (1...12).contains(v.0) {
                return (((v.0 % 12) + (suffix.hasPrefix("p") ? 12 : 0)) * 60 + v.1, 1)
            }
            return nil
        }
        if let next, ["am", "pm"].contains(next), let v = hm(Substring(t)), (1...12).contains(v.0) {
            return (((v.0 % 12) + (next.hasPrefix("p") ? 12 : 0)) * 60 + v.1, 2)
        }
        if t.contains(":"), let v = hm(Substring(t)), v.0 < 24 {
            // Nothing's due at 3:30 in the night, and 11:59 is the end of the day. (03:30 and 15:30 are what they say.)
            let evening = !t.hasPrefix("0") && ((1...6).contains(v.0) || v == (11, 59))
            return ((v.0 + (evening ? 12 : 0)) * 60 + v.1, 1)
        }
        return nil
    }

    /// A word that sends a task to a station, like MIDTERM or QUIZ, is no class.
    private static func namesStation(_ word: String, _ stations: [StationDef]) -> Bool {
        let word = word.lowercased()
        return stations.contains { s in
            ([s.name] + s.keywords).contains { k in
                let k = k.trimmingCharacters(in: .whitespaces).lowercased()
                return !k.isEmpty && (word == k || word == k + "s")
            }
        }
    }

    static func isCourseLike(_ s: String) -> Bool {
        // FDNACCT, NSTP101, LCFAITH: capitals, 4–8 letters, maybe up to 3 digits; all-letter codes need 5+ letters.
        let letters = s.prefix { $0.isLetter }
        let digits = s.dropFirst(letters.count)
        guard letters.count >= 4, letters.count <= 8, letters.allSatisfy({ $0.isUppercase }),
              digits.count <= 3, digits.allSatisfy({ $0.isNumber }) else { return false }
        return !digits.isEmpty || letters.count >= 5
    }
}
