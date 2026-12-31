import Foundation

enum SourceKind: String, CaseIterable, Codable, Identifiable, Hashable {
    case canvas, classroom, google, apple, gmail, manual

    var id: String { rawValue }

    /// What you can connect. `manual` is tasks you add yourself in the app. The others are only on tasks that were read before
    /// Listy stopped connecting to AnimoSpace and Google.
    static let services: [SourceKind] = [.apple]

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
    /// Set on calendar events that earlier versions made as copies of AnimoSpace deadlines.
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

    // (Each asks the first entry for just the one thing: taking all of `lead` along for it, thousands of times in a row, adds up.)
    var id: String { entries[0].id }
    var lead: SourceEntry { entries[0] }
    var title: String { entries[0].title }
    var start: Date { entries[0].start }
    var end: Date? { entries[0].end }
    var allDay: Bool { entries[0].allDay }
    var kind: String { entries[0].kind }
    var course: String? { first { $0.course } }
    var done: Bool { entries.contains { $0.done } }
    /// The repeating task of yours that it's one date of. (A school task that took one in stands by itself.)
    var series: String? { entries[0].seriesID }
    var repeatRule: RepeatRule? { first { $0.repeatRule } }
    /// An activity with no due date: it lives in the "No due date" lists, never on a calendar day.
    var undated: Bool { entries[0].undated }

    /// The first of its entries that says something.
    func first<T>(_ part: (SourceEntry) -> T?) -> T? {
        for i in entries.indices { if let found = part(entries[i]) { return found } }
        return nil
    }

    var sources: [SourceKind] {
        var seen: [SourceKind] = []
        for i in entries.indices where !seen.contains(entries[i].source) { seen.append(entries[i].source) }
        return seen
    }

    func occurs(on day: Date, cal: Calendar) -> Bool { cal.dateInterval(of: .day, for: day).map { occurs(in: $0) } ?? false }

    /// The same for a day that's been worked out already, from its midnight to the next.
    func occurs(in day: DateInterval) -> Bool {
        guard start < day.end else { return false }
        // An event from Friday evening to Sunday noon is on all three. (A task is on the day it's due, unless it's for whole
        // days.)
        if allDay || !isTask, let end, end > start { return end > day.start }
        return start >= day.start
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

enum AppError: LocalizedError {
    case other(String)

    var errorDescription: String? {
        switch self {
        case .other(let s): return s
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

    /// What went wrong the last time it was read, if anything did.
    var trouble: String? {
        switch self {
        case .warning(let s), .error(let s): return s
        case .off, .ok: return nil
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

    static func similarity(_ a: String, _ b: String) -> Double { similarity(words(a), words(b)) }

    private static func similarity(_ wa: Set<String>, _ wb: Set<String>) -> Double {
        guard !wa.isEmpty, !wb.isEmpty else { return 0 }
        return Double(wa.intersection(wb).count) / Double(min(wa.count, wb.count))
    }

    /// How surely two titles are about the same thing, or nil when they aren't. When each says something the other doesn't,
    /// more of the rest has to be alike: "Module 3 Quiz" isn't "Module 3 Reflection".
    private static func alike(_ wa: Set<String>, _ wb: Set<String>) -> Double? {
        let alike = similarity(wa, wb)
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
    /// "No." and the like, between a word and its number.
    private static let no = try? NSRegularExpression(pattern: #"\b(no|nos|num|number)\b\.?"#)

    /// Each number in a title with the word it goes with: "Quiz No. 4 (Chapters 5-7)" has quiz 4 and chapters 5, 6 and 7.
    static func numbers(_ s: String) -> [String: Set<String>] {
        // (Most titles have none, and that's much quicker to see.)
        guard s.unicodeScalars.contains(where: { $0.properties.generalCategory == .decimalNumber }), let find = numbered, let no else { return [:] }
        let low = s.lowercased()
        let plain = no.stringByReplacingMatches(in: low, range: NSRange(low.startIndex..., in: low), withTemplate: " ")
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
    static func sameNumber(_ a: String, _ b: String) -> Bool? { sameNumber(numbers(a), numbers(b)) }

    private static func sameNumber(_ x: [String: Set<String>], _ y: [String: Set<String>]) -> Bool? {
        let both = x.keys.filter { y[$0] != nil }
        guard !both.isEmpty else { return nil }
        return both.allSatisfy { !(x[$0] ?? []).isDisjoint(with: y[$0] ?? []) }
    }

    private static let test: Set<String> = [
        "quiz", "quizzes", "exam", "exams", "examination", "test", "long", "short", "lt", "midterm", "midterms", "final", "finals",
        "no", "number"
    ]

    /// A task and what its title says. (Worked out once, and only when there's another one to compare it with.)
    private final class Said {
        let entry: SourceEntry
        /// Without its course.
        private lazy var title = stripCourse(entry)
        lazy var words = Grouper.words(title)
        lazy var numbers = Grouper.numbers(title)
        /// Only says that it's a quiz or an exam ("Quiz", "Midterm exam 2"), not what about.
        lazy var isBare = words.allSatisfy { test.contains($0) || Int($0) != nil }

        init(_ entry: SourceEntry) { self.entry = entry }
    }

    /// How a task can turn out to be one that's there already, the surest first.
    private enum Match: Int { case title, test }

    /// Whether `e` is the task in `g`, found in another place on the same day. When in doubt it isn't: two tickets for one task
    /// are better than a task that's hidden in another.
    private static func match(_ g: [Said], _ e: Said) -> Match? {
        let lead = g[0].entry, new = e.entry
        if let a = lead.course, let b = new.course, a != b { return nil }
        // An event never takes in a task ("Christmas" and "Buy Christmas gifts"): events aren't on any list of things to do.
        if new.isTask && !lead.isTask { return nil }
        if !lead.allDay && !new.allDay && abs(lead.start.timeIntervalSince(new.start)) > 3 * 3600 { return nil }
        // Two that AnimoSpace lists are two tasks, however alike: two quizzes due the same night. So are two you typed in, and
        // two in the same calendar.
        if new.apart == true || g.contains(where: { $0.entry.apart == true || sameList($0.entry, new) }) { return nil }
        let same = g.map { sameNumber($0.numbers, e.numbers) }
        if same.contains(false) { return nil }
        // Only "Quiz" can be any class's: it's Quiz 3 when it's the same class, and nothing says so otherwise.
        let sameClass = new.course != nil && g.contains { $0.entry.course == new.course }
        func isAnyones(_ x: Said) -> Bool {
            !sameClass && (e.isBare || x.isBare) && e.numbers.isEmpty != x.numbers.isEmpty
        }
        if g.contains(where: { alike($0.words, e.words) != nil && !isAnyones($0) }) { return .title }
        // "FDNACCT quiz" in your calendar is the quiz AnimoSpace has for that class at that time.
        if let a = lead.course, a == new.course, lead.kind == new.kind, ["Exam", "Quiz"].contains(new.kind),
           same.contains(true) || e.isBare || g[0].isBare { return .test }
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
    private static func closeness(_ g: [Said], _ e: Said) -> Double {
        // (Counting all their words: "Reading log reflection" is more like itself than like "Reading log".)
        g.map { Double($0.words.intersection(e.words).count) / Double(max(1, $0.words.union(e.words).count)) }.max() ?? 0
    }

    /// Where a task is already, by what can't be a coincidence: the same one, the same page, or a copy of it.
    private struct Links {
        private var ids: [String: Int] = [:], pages: [URL: Int] = [:], copies: [String: Int] = [:], originals: [String: Int] = [:]

        func place(of e: SourceEntry) -> Int? {
            [ids[e.id], e.canvasURL.flatMap { pages[$0] }, copies[CanvasCopy.key(e)], e.mirrorKey.flatMap { originals[$0] }].compactMap { $0 }.min()
        }

        mutating func add(_ e: SourceEntry, at i: Int) {
            func first(_ there: Int?) -> Int { min(there ?? i, i) }
            ids[e.id] = first(ids[e.id])
            if let u = e.canvasURL { pages[u] = first(pages[u]) }
            if let k = e.mirrorKey { copies[k] = first(copies[k]) }
            let key = CanvasCopy.key(e)
            originals[key] = first(originals[key])
        }
    }

    static func group(_ entries: [SourceEntry], cal: Calendar) -> [DeadlineGroup] {
        var groups: [[Said]] = [], links = Links()
        // (Each is only compared with what's on its own day. After a year of tasks, nearly all of them are on another one.)
        var days: [Date: [Int]] = [:]
        // AnimoSpace's own first, and then each one from elsewhere goes with the one it's most surely the same as.
        for entry in entries.sorted(by: { ($0.source.rank, $0.start) < ($1.source.rank, $1.start) }) {
            let e = Said(entry), day = cal.startOfDay(for: entry.start)
            var best = links.place(of: entry)
            if best == nil {
                var how: Match?
                for i in days[day] ?? [] {
                    guard let now = match(groups[i], e) else { continue }
                    if let at = best, let was = how {
                        // (Two with a title like it: the one that's most like it.)
                        let closer = now == .title && was == .title && closeness(groups[i], e) > closeness(groups[at], e)
                        guard now.rawValue < was.rawValue || closer else { continue }
                    }
                    (best, how) = (i, now)
                }
            }
            if let i = best {
                groups[i].append(e)
            } else {
                days[day, default: []].append(groups.count)
                groups.append([e])
            }
            links.add(entry, at: best ?? groups.count - 1)
        }
        return groups.map { said in
            guard said.count > 1 else { return DeadlineGroup(entries: [said[0].entry]) }
            var g = DeadlineGroup(entries: said.map(\.entry).sorted { $0.source.rank < $1.source.rank })
            if Set(g.entries.map { cal.startOfDay(for: $0.start) }).count > 1 {
                g.conflict = "Sources disagree on the date. Check each one below."
            }
            return g
        }
        .sorted { $0.start < $1.start }
    }
}

// MARK: - Copies of AnimoSpace deadlines in your calendars

/// Earlier versions could put them there. Listy still knows one when it sees it, so a task and its copy are one ticket.
enum CanvasCopy {
    static let appleMarkerPrefix = "animo-key:"

    static func key(_ e: SourceEntry) -> String {
        "canvas:" + (e.canvasURL?.absoluteString ?? e.id)
    }

    static func appleMarker(in notes: String?) -> String? {
        guard let notes, let r = notes.range(of: appleMarkerPrefix) else { return nil }
        return String(notes[r.upperBound...])
            .components(separatedBy: .newlines).first?
            .trimmingCharacters(in: .whitespaces)
    }
}
