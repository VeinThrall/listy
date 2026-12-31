import Foundation

enum SourceKind: String, CaseIterable, Codable, Identifiable, Hashable {
    case canvas, classroom, google, apple, gmail, manual

    var id: String { rawValue }

    /// The services you connect. `manual` is tasks you add yourself in the app.
    static let services: [SourceKind] = [.canvas, .classroom, .google, .apple, .gmail]

    var label: String {
        switch self {
        case .canvas: return "AnimoSpace"
        case .classroom: return "Google Classroom"
        case .google: return "Google Calendar"
        case .apple: return "Apple Calendar"
        case .gmail: return "Gmail"
        case .manual: return "Added by you"
        }
    }

    var shortLabel: String {
        switch self {
        case .canvas: return "AnimoSpace"
        case .classroom: return "Classroom"
        case .google: return "Google"
        case .apple: return "Apple"
        case .gmail: return "Gmail"
        case .manual: return "You"
        }
    }

    /// Lower rank wins when choosing which entry leads a group.
    var rank: Int { SourceKind.allCases.firstIndex(of: self) ?? 0 }
}

/// One item as one source reports it.
struct SourceEntry: Identifiable, Hashable {
    var id: String
    var source: SourceKind
    var title: String
    var start: Date
    var end: Date?
    var allDay: Bool = false
    var course: String?
    var kind: String = "Event"
    var webURL: URL?
    var canvasURL: URL?
    var detail: String?
    var note: String?
    var done: Bool = false
    // Write-back information (calendar sources only)
    var calendarID: String?
    var externalID: String?
    var writable: Bool = false
    /// Set on calendar events this app created as copies of Canvas deadlines.
    var mirrorKey: String?
    /// For your own repeating tasks: the series this date belongs to, and how often it repeats.
    var seriesID: String?
    var repeatRule: RepeatRule?
    /// No due date (an open-ended activity). `start` then only records when it was found.
    var undated: Bool = false
    /// Your own task that stands by itself, however much it looks like another. (Optional so older caches still load.)
    var apart: Bool?
    /// The station you picked for a task of your own. (Optional so older caches still load.)
    var station: String?
    /// When the email it was found in came. (Optional so older caches still load.)
    var sent: Date?

    init(id: String, source: SourceKind, title: String, start: Date) {
        self.id = id
        self.source = source
        self.title = title
        self.start = start
    }
}

/// Saved in the launch cache (sources-cache.json) so tasks show before the first sync.
extension SourceEntry: Codable {}

extension SourceEntry {
    /// Events, holidays and birthdays are shown but aren't things to finish. What you add yourself always is, even in a
    /// station that you called "Event".
    var isTask: Bool { source == .manual || !["Event", "Holiday", "Birthday"].contains(kind) }
}

/// The same deadline or event, possibly reported by several sources.
struct DeadlineGroup: Identifiable, Hashable {
    var entries: [SourceEntry]
    var conflict: String?

    var id: String { entries[0].id }
    var lead: SourceEntry { entries[0] }
    var title: String { lead.title }
    var start: Date { lead.start }
    var end: Date? { lead.end }
    var allDay: Bool { lead.allDay }
    var kind: String { lead.kind }
    var course: String? { entries.compactMap { $0.course }.first }
    var done: Bool { entries.contains { $0.done } }
    /// The repeating task of yours that it's one date of. (A school task that took one in stands by itself.)
    var series: String? { lead.seriesID }
    var repeatRule: RepeatRule? { entries.compactMap { $0.repeatRule }.first }
    /// An activity with no due date: it lives in the "No due date" lists, never on a calendar day.
    var undated: Bool { lead.undated }

    var sources: [SourceKind] {
        var seen: [SourceKind] = []
        for e in entries where !seen.contains(e.source) { seen.append(e.source) }
        return seen
    }

    func occurs(on day: Date, cal: Calendar) -> Bool {
        let s = cal.startOfDay(for: start)
        if allDay {
            let fallbackEnd = cal.date(byAdding: .day, value: 1, to: s) ?? s
            var endExclusive = end ?? fallbackEnd
            if endExclusive <= s { endExclusive = fallbackEnd }
            return day >= s && day < endExclusive
        }
        // An event from Friday evening to Sunday noon is on all three. (A task is on the day it's due.)
        if !isTask, let end, end > start {
            return cal.startOfDay(for: day) >= s && cal.startOfDay(for: day) < end
        }
        return cal.isDate(start, inSameDayAs: day)
    }
}

struct EventDraft: Identifiable {
    let id = UUID()
    var target: SourceKind
    var calendarID: String
    var externalID: String?
    var originalStart: Date?
    var title: String
    var start: Date
    var end: Date
    var allDay: Bool
    var notes: String
}

struct FoundDate: Equatable {
    let date: Date
    let allDay: Bool
}

enum AppError: LocalizedError {
    case setup(String)
    case auth(String)
    case other(String)

    var errorDescription: String? {
        switch self {
        case .setup(let s), .auth(let s), .other(let s): return s
        }
    }
}

enum SourceStatus: Equatable {
    case off
    case ok(Int)
    case warning(String)
    case error(String)

    var text: String {
        switch self {
        case .off: return "Off"
        case .ok(let n): return n == 1 ? "1 item" : "\(n) items"
        case .warning(let s), .error(let s): return s
        }
    }

    var isError: Bool {
        if case .error = self { return true }
        return false
    }
}

// MARK: - Grouping duplicates

enum Grouper {
    static let stop: Set<String> = [
        "the", "a", "an", "for", "on", "of", "to", "in", "at", "and", "by",
        "reminder", "submission", "re", "fwd", "due", "date", "changed", "created", "assignment"
    ]

    static func words(_ s: String) -> Set<String> {
        let cleaned = String(s.lowercased().map { ($0.isLetter || $0.isNumber) ? $0 : " " })
        return Set(cleaned.split(separator: " ").map(String.init).filter { !stop.contains($0) })
    }

    static func similarity(_ a: String, _ b: String) -> Double {
        let wa = words(a), wb = words(b)
        guard !wa.isEmpty, !wb.isEmpty else { return 0 }
        return Double(wa.intersection(wb).count) / Double(min(wa.count, wb.count))
    }

    /// How surely two titles are about the same thing, or nil when they aren't. When each says something the other doesn't,
    /// more of the rest has to be alike: "Module 3 Quiz" isn't "Module 3 Reflection".
    static func alike(_ a: String, _ b: String) -> Double? {
        let alike = similarity(a, b)
        let wa = words(a), wb = words(b)
        let oneInTheOther = wa.isSubset(of: wb) || wb.isSubset(of: wa)
        return alike >= (oneInTheOther ? 0.6 : 0.75) ? alike : nil
    }

    static func stripCourse(_ e: SourceEntry) -> String {
        guard let c = e.course else { return e.title }
        return e.title.replacingOccurrences(of: c, with: "", options: .caseInsensitive)
    }

    /// Words before a number that make it a date or a time, not which one it is.
    private static let when: Set<String> = [
        "jan", "january", "feb", "february", "mar", "march", "apr", "april", "may", "jun", "june", "jul", "july", "aug", "august",
        "sep", "sept", "september", "oct", "october", "nov", "november", "dec", "december",
        "mon", "tue", "wed", "thu", "fri", "sat", "sun", "before", "until", "from"
    ]

    /// (From the start of a word only: tried from each of its letters, a very long one takes forever.)
    private static let numbered = try? NSRegularExpression(
        pattern: #"(?<!\p{L})(\p{L}+)[^\p{L}\p{N}]{0,3}(\d+(?:\.\d+)*(?:(?:[-–]|\s+to\s+|\s+and\s+|\s*[,&]\s*)\d+(?:\.\d+)*)*)(?![\p{L}\p{N}])"#)

    /// Each number in a title with the word it goes with: "Quiz No. 4 (Chapters 5-7)" has quiz 4 and chapters 5, 6 and 7.
    static func numbers(_ s: String) -> [String: Set<String>] {
        let plain = s.lowercased().replacingOccurrences(of: #"\b(no|nos|num|number)\b\.?"#, with: " ", options: .regularExpression)
        guard let find = numbered else { return [:] }
        let text = plain as NSString
        var out: [String: Set<String>] = [:]
        for m in find.matches(in: plain, range: NSRange(location: 0, length: text.length)) {
            var word = text.substring(with: m.range(at: 1))
            if stop.contains(word) || when.contains(word) { continue }
            if word.hasSuffix("zzes") { word.removeLast(3) } else if word.count > 3, word.hasSuffix("s") { word.removeLast() }
            let said = text.substring(with: m.range(at: 2))
            var all = said.components(separatedBy: CharacterSet(charactersIn: "0123456789.").inverted)
                .filter { !$0.isEmpty }.map { n in Int(n).map(String.init) ?? n }
            if all.count == 2, !said.contains(","), !said.contains("&"), !said.contains("and"),
               let a = Int(all[0]), let b = Int(all[1]), a < b, b - a < 30 {
                all = (a...b).map(String.init)
            }
            out[word, default: []].formUnion(all)
        }
        return out
    }

    /// Whether two titles number the same thing: the same way (true) or not (false, like Quiz 3 and Quiz 4). Nil when they
    /// don't say.
    static func sameNumber(_ a: String, _ b: String) -> Bool? {
        let x = numbers(a), y = numbers(b)
        let both = x.keys.filter { y[$0] != nil }
        guard !both.isEmpty else { return nil }
        return both.allSatisfy { !(x[$0] ?? []).isDisjoint(with: y[$0] ?? []) }
    }

    private static let test: Set<String> = [
        "quiz", "quizzes", "exam", "exams", "examination", "test", "long", "short", "lt", "midterm", "midterms", "final", "finals",
        "no", "number"
    ]

    /// Only says that it's a quiz or an exam ("Quiz", "Midterm exam 2"), not what about.
    static func isBare(_ title: String) -> Bool {
        words(title).allSatisfy { test.contains($0) || Int($0) != nil }
    }

    /// How a task can turn out to be one that's there already, the surest first.
    enum Match: Int { case link, title, test }

    /// Whether `e` is the task in `g`, found in another place. When in doubt it isn't: two tickets for one task are better
    /// than a task that's hidden in another.
    static func match(_ g: DeadlineGroup, _ e: SourceEntry, cal: Calendar) -> Match? {
        for x in g.entries {
            if x.id == e.id { return .link }
            if let a = x.canvasURL, let b = e.canvasURL, a == b { return .link }
            if let k = x.mirrorKey, k == CanvasCopy.key(e) { return .link }
            if let k = e.mirrorKey, k == CanvasCopy.key(x) { return .link }
        }
        let lead = g.entries[0]
        // (No day is longer than 25 hours, and that's much quicker to see than whether it's the same one.)
        guard abs(lead.start.timeIntervalSince(e.start)) <= 25 * 3600, cal.isDate(lead.start, inSameDayAs: e.start) else { return nil }
        if let a = lead.course, let b = e.course, a != b { return nil }
        // An event never takes in a task ("Christmas" and "Buy Christmas gifts"): events aren't on any list of things to do.
        if e.isTask && !lead.isTask { return nil }
        if !lead.allDay && !e.allDay && abs(lead.start.timeIntervalSince(e.start)) > 3 * 3600 { return nil }
        // Two that AnimoSpace lists are two tasks, however alike: two quizzes due the same night. So are two you typed in, and
        // two in the same calendar.
        if e.apart == true || g.entries.contains(where: { $0.apart == true || sameList($0, e) }) { return nil }
        let title = stripCourse(e)
        let same = g.entries.map { sameNumber(stripCourse($0), title) }
        if same.contains(false) { return nil }
        // Only "Quiz" can be any class's: it's Quiz 3 when it's the same class, and nothing says so otherwise.
        let sameClass = e.course != nil && g.entries.contains { $0.course == e.course }
        func isAnyones(_ other: String) -> Bool {
            !sameClass && (isBare(title) || isBare(other)) && numbers(title).isEmpty != numbers(other).isEmpty
        }
        if g.entries.contains(where: { x in
            let other = stripCourse(x)
            return alike(other, title) != nil && !isAnyones(other)
        }) { return .title }
        // "FDNACCT quiz" in your calendar is the quiz AnimoSpace has for that class at that time.
        if let a = lead.course, a == e.course, lead.kind == e.kind, ["Exam", "Quiz"].contains(e.kind),
           same.contains(true) || isBare(title) || isBare(stripCourse(lead)) { return .test }
        return nil
    }

    /// Both from one place that has each thing once. (There can be several emails about one task.)
    private static func sameList(_ a: SourceEntry, _ b: SourceEntry) -> Bool {
        guard a.source == b.source else { return false }
        switch a.source {
        case .canvas, .classroom, .manual: return a.isTask && b.isTask
        case .google, .apple: return a.calendarID == b.calendarID
        default: return false
        }
    }

    /// How alike the title is to the one in the ticket that's most like it.
    private static func closeness(_ g: DeadlineGroup, _ e: SourceEntry) -> Double {
        // (Counting all their words: "Reading log reflection" is more like itself than like "Reading log".)
        g.entries.map { x in
            let a = words(stripCourse(x)), b = words(stripCourse(e))
            return Double(a.intersection(b).count) / Double(max(1, a.union(b).count))
        }.max() ?? 0
    }

    static func group(_ entries: [SourceEntry], cal: Calendar) -> [DeadlineGroup] {
        var groups: [DeadlineGroup] = []
        // AnimoSpace's own first, and then each one from elsewhere goes with the one it's most surely the same as.
        for e in entries.sorted(by: { ($0.source.rank, $0.start) < ($1.source.rank, $1.start) }) {
            var best: (at: Int, how: Match)?
            for i in groups.indices {
                guard let how = match(groups[i], e, cal: cal) else { continue }
                if let best {
                    // (Two with a title like it: the one that's most like it.)
                    let closer = how == .title && best.how == .title && closeness(groups[i], e) > closeness(groups[best.at], e)
                    guard how.rawValue < best.how.rawValue || closer else { continue }
                }
                best = (i, how)
                if how == .link { break }
            }
            if let i = best?.at {
                groups[i].entries.append(e)
            } else {
                groups.append(DeadlineGroup(entries: [e]))
            }
        }
        for i in groups.indices {
            groups[i].entries.sort { $0.source.rank < $1.source.rank }
            let days = Set(groups[i].entries.map { cal.startOfDay(for: $0.start) })
            if days.count > 1 {
                groups[i].conflict = "Sources disagree on the date. Check each one below."
            }
        }
        return groups.sorted { $0.start < $1.start }
    }
}

// MARK: - Copies of Canvas deadlines in calendars

enum CanvasCopy {
    static let appleMarkerPrefix = "animo-key:"

    static func key(_ e: SourceEntry) -> String {
        "canvas:" + (e.canvasURL?.absoluteString ?? e.id)
    }

    static func title(_ e: SourceEntry) -> String {
        [e.course, e.title].compactMap { $0 }.joined(separator: " · ") + " (due)"
    }

    /// What's in the notes of a copy in Apple's calendar. (The last line says which task it's of, and that it's Listy's.)
    static func appleNotes(_ key: String) -> String {
        "Copied from AnimoSpace by Listy. Changes here are overwritten on the next sync.\n\(appleMarkerPrefix)\(key)"
    }

    static func appleMarker(in notes: String?) -> String? {
        guard let notes, let r = notes.range(of: appleMarkerPrefix) else { return nil }
        return String(notes[r.upperBound...])
            .components(separatedBy: .newlines).first?
            .trimmingCharacters(in: .whitespaces)
    }

    /// How far back Listy looks for copies it made: a task that was moved to a later day keeps the one it had.
    static let reach: TimeInterval = 90 * 86_400

    /// What's copied into your calendar: school tasks that aren't over, today's too. (Not what isn't due, like a class
    /// meeting, and nothing from courses you hid.)
    static func wanted(_ entries: [SourceEntry], hiding hidden: Set<String>, cal: Calendar, now: Date) -> [SourceEntry] {
        CourseInfo.visible(entries, hiding: hidden).filter { e in
            e.isTask && !e.done && (e.allDay ? e.start >= cal.startOfDay(for: now) : e.start > now)
        }
    }

    /// The copies there are, by task, and the ones that are there a second time.
    static func sorted<Copy>(_ found: [(key: String, copy: Copy)]) -> (byKey: [String: Copy], twice: [Copy]) {
        var byKey: [String: Copy] = [:]
        var twice: [Copy] = []
        for f in found {
            if byKey[f.key] == nil { byKey[f.key] = f.copy } else { twice.append(f.copy) }
        }
        return (byKey, twice)
    }
}

// MARK: - Course codes

enum CourseCode {
    /// "[1261_FDNBUSM_C08B] - BUSINESS ..." or "1261_FDNBUSM_C08B" -> "FDNBUSM"
    static func fromCanvas(_ s: String?) -> String? {
        guard let s, let g = s.firstGroups(#"\d{3,5}_([A-Za-z][A-Za-z0-9]{2,11})_"#), let code = g[1] else { return nil }
        return code.uppercased()
    }

    /// Best guess for a Classroom class name such as "FDNACCT C08B - Accounting".
    static func guess(_ name: String?) -> String? {
        guard let name, !name.isEmpty else { return nil }
        if let c = fromCanvas(name) { return c }
        if let g = name.firstGroups(#"\b([A-Z]{3,8}[0-9]{0,3}[A-Z]?)\b"#), let code = g[1], code.count >= 4 { return code }
        return String(name.prefix(18))
    }
}
