import Foundation

/// AnimoSpace's tasks, from the calendar link that Canvas gives each student for other calendar apps. Listy fetches that one
/// address and nothing else: it has no sign-in to AnimoSpace and doesn't use Canvas's API.
///
/// It brings what has a due date, from about 30 days back to a year ahead. It doesn't say what you've turned in, and it has no
/// announcements, files or work without a due date.
enum CanvasFeed {
    /// How far back the link goes. (A day less than it does, so nothing falls in between.)
    static let reach: TimeInterval = 29 * 86_400

    static func fetch(_ link: String?, from: Date, to: Date, tz: TimeZone) async -> Result<[SourceEntry], Error> {
        do {
            guard let link else { throw AppError.setup("Connect AnimoSpace's calendar in Connections.") }
            return .success(entries(try await ICS.fetch(link), tz: tz, from: from, to: to))
        } catch let e as HTTPError where [401, 403, 404, 410].contains(e.status) {
            return .failure(AppError.auth("AnimoSpace doesn't know your calendar link any more. Copy it again and connect it in Connections."))
        } catch {
            return .failure(error)
        }
    }

    static func entries(_ text: String, tz: TimeZone, from: Date, to: Date) -> [SourceEntry] {
        ICS.parse(text, defaultTZ: tz).compactMap { ev in
            guard let start = ev.start, start >= from, start <= to else { return nil }
            var title = ev.summary
            var course: String?
            if let g = ev.summary.firstGroups(#"^(.*?)\s*\[([^\]]+)\]\s*$"#), let t = g[1], let ctx = g[2] {
                title = t
                course = CourseCode.fromCanvas(ctx) ?? ctx
            }
            var e = SourceEntry(id: "canvas:ics:\(ev.uid)", source: .canvas, title: title, start: start)
            e.end = ev.end
            e.allDay = ev.allDay
            e.course = course
            let lower = title.lowercased()
            if lower.contains("exam") {
                e.kind = "Exam"
            } else if lower.contains("quiz") {
                e.kind = "Quiz"
            } else if ev.uid.contains("assignment") && (lower.contains("discussion") || lower.contains("forum")) {
                // Graded discussions come through the feed as assignments.
                e.kind = "Discussion"
            } else {
                e.kind = ev.uid.contains("assignment") ? "Assignment" : "Event"
            }
            e.canvasURL = assignmentURL(from: ev.url)
            e.webURL = e.canvasURL
            // (Its instructions, when the teacher wrote any: Exam Prep looks in them for what's covered.)
            let words = (ev.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !words.isEmpty { e.note = String(words.prefix(2000)) }
            return e
        }
    }

    /// Turns a Canvas calendar link (…include_contexts=course_123…#assignment_456) into the assignment page.
    static func assignmentURL(from u: URL?) -> URL? {
        guard let u, let host = u.host else { return u }
        let s = u.absoluteString
        guard let g = s.firstGroups(#"course_(\d+).*#assignment_(\d+)"#), let c = g[1], let a = g[2] else { return u }
        return URL(string: "https://\(host)/courses/\(c)/assignments/\(a)")
    }

    // MARK: What was known before

    /// What the link brought, with what Listy knew already:
    /// - what AnimoSpace said was turned in, when Listy could still ask it, stays done
    /// - a task keeps the page it had (a quiz's is another one in the link), so your ticks, steps and notes stay on it
    /// - work from before the link's reach stays, back to `since`, so the term's counts don't shrink
    static func merged(_ feed: [SourceEntry], with last: [SourceEntry]?, since: Date, now: Date = Date()) -> [SourceEntry] {
        guard let last, !last.isEmpty else { return feed }
        // (Work that was graded has a page of its own, under its assignment's.)
        func assignment(_ e: SourceEntry) -> String? { e.canvasURL?.path.firstGroups(#"/courses/(\d+/assignments/\d+)"#)?[1] }
        func name(_ e: SourceEntry) -> String { "\(e.title)|\(e.course ?? "")|\(e.start.timeIntervalSince1970)" }
        var byID: [String: Int] = [:], byLink: [URL: Int] = [:], byAssignment: [String: Int] = [:], byName: [String: [Int]] = [:]
        for (i, old) in last.enumerated() {
            byID[old.id] = i
            if let u = old.canvasURL { byLink[u] = i }
            if let a = assignment(old) { byAssignment[a] = i } else { byName[name(old), default: []].append(i) }
        }
        var used = Set<Int>()
        var found: [Int: Int] = [:]
        // The surest first, for all of them, before any goes by its name.
        for (n, e) in feed.enumerated() {
            let i = byID[e.id] ?? e.canvasURL.flatMap { byLink[$0] } ?? assignment(e).flatMap { byAssignment[$0] }
            if let i, used.insert(i).inserted { found[n] = i }
        }
        let names = Dictionary(grouping: feed.indices.filter { found[$0] == nil }, by: { name(feed[$0]) })
        for (key, here) in names {
            // Two that are called the same and due together are still two: then nobody can say which is which.
            let there = (byName[key] ?? []).filter { !used.contains($0) }
            guard here.count == 1, there.count == 1 else { continue }
            used.insert(there[0])
            found[here[0]] = there[0]
        }
        var out: [SourceEntry] = []
        for (n, e) in feed.enumerated() {
            var e = e
            if let old = found[n].map({ last[$0] }) {
                if let u = old.canvasURL {
                    e.canvasURL = u
                    e.webURL = u
                }
                e.course = old.course ?? e.course
                if old.kind == "Quiz", e.kind == "Assignment" { e.kind = "Quiz" }
                if old.done {
                    e.done = true
                    // ("Excused" isn't "Submitted".)
                    e.note = old.note ?? "Submitted"
                }
            }
            out.append(e)
        }
        let edge = now.addingTimeInterval(-reach)
        for (i, old) in last.enumerated() where !used.contains(i) && old.start < edge && old.start >= since { out.append(old) }
        return out
    }
}
