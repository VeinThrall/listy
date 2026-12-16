import Foundation

enum SourceKind: String, CaseIterable, Codable, Identifiable, Hashable {
    case canvas, classroom, google, apple, gmail, manual

    var id: String { rawValue }

    /// The services you connect. `manual` is tasks you add yourself in the app.
    static let services: [SourceKind] = [.canvas, .classroom, .google, .apple, .gmail]

    var label: String {
        switch self {
        case .canvas: return "AnimoSpace Canvas"
        case .classroom: return "Google Classroom"
        case .google: return "Google Calendar"
        case .apple: return "Apple Calendar"
        case .gmail: return "Gmail"
        case .manual: return "Added by you"
        }
    }

    var shortLabel: String {
        switch self {
        case .canvas: return "Canvas"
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

    init(id: String, source: SourceKind, title: String, start: Date) {
        self.id = id
        self.source = source
        self.title = title
        self.start = start
    }
}

/// Saved in the launch cache (sources-cache.json) so tasks show before the first sync.
extension SourceEntry: Codable {}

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
    var series: String? { entries.compactMap { $0.seriesID }.first }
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

struct FoundDate {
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

    static func stripCourse(_ e: SourceEntry) -> String {
        guard let c = e.course else { return e.title }
        return e.title.replacingOccurrences(of: c, with: "", options: .caseInsensitive)
    }

    static func matches(_ g: DeadlineGroup, _ e: SourceEntry, cal: Calendar) -> Bool {
        for x in g.entries {
            if let a = x.canvasURL, let b = e.canvasURL, a == b { return true }
            if let k = x.mirrorKey, k == CanvasCopy.key(e) { return true }
            if let k = e.mirrorKey, k == CanvasCopy.key(x) { return true }
        }
        let lead = g.entries[0]
        guard cal.isDate(lead.start, inSameDayAs: e.start) else { return false }
        if let a = lead.course, let b = e.course, a != b { return false }
        if !lead.allDay && !e.allDay && abs(lead.start.timeIntervalSince(e.start)) > 3 * 3600 { return false }
        if let a = lead.course, a == e.course, lead.kind == e.kind, ["Exam", "Quiz"].contains(e.kind) { return true }
        return g.entries.contains { similarity(stripCourse($0), stripCourse(e)) >= 0.6 }
    }

    static func group(_ entries: [SourceEntry], cal: Calendar) -> [DeadlineGroup] {
        var groups: [DeadlineGroup] = []
        for e in entries.sorted(by: { $0.start < $1.start }) {
            if let i = groups.firstIndex(where: { matches($0, e, cal: cal) }) {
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

    static func appleMarker(in notes: String?) -> String? {
        guard let notes, let r = notes.range(of: appleMarkerPrefix) else { return nil }
        return String(notes[r.upperBound...])
            .components(separatedBy: .newlines).first?
            .trimmingCharacters(in: .whitespaces)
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
