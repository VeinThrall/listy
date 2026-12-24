import Foundation

/// Google Classroom, read-only: your active classes, their classwork, and your own submissions.
/// Scopes: classroom.courses.readonly + classroom.coursework.me.readonly.
struct ClassroomClient {
    let token: String
    static let base = "https://classroom.googleapis.com/v1"

    struct Course: Decodable {
        let id: String
        let name: String?
        let section: String?
        let alternateLink: String?
    }
    struct CourseList: Decodable { let courses: [Course]?; let nextPageToken: String? }

    struct DateParts: Decodable { let year: Int?; let month: Int?; let day: Int? }
    struct TimeParts: Decodable { let hours: Int?; let minutes: Int? }

    struct CourseWork: Decodable {
        let id: String
        let title: String?
        let dueDate: DateParts?
        let dueTime: TimeParts?
        let alternateLink: String?
        let workType: String?
        let state: String?
    }
    struct CourseWorkList: Decodable { let courseWork: [CourseWork]?; let nextPageToken: String? }

    struct Submission: Decodable { let courseWorkId: String?; let state: String? }
    struct SubmissionList: Decodable { let studentSubmissions: [Submission]?; let nextPageToken: String? }

    private func get<T: Decodable>(_ path: String, _ query: [URLQueryItem]) async throws -> T {
        guard var c = URLComponents(string: Self.base + path) else { throw URLError(.badURL) }
        c.queryItems = query
        guard let url = c.url else { throw URLError(.badURL) }
        var r = URLRequest(url: url)
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return try await HTTP.json(r)
    }

    func courses() async throws -> [Course] {
        var out: [Course] = []
        var page: String?
        var pages = 0
        repeat {
            var q = [URLQueryItem(name: "studentId", value: "me"),
                     URLQueryItem(name: "courseStates", value: "ACTIVE"),
                     URLQueryItem(name: "pageSize", value: "100")]
            if let page { q.append(URLQueryItem(name: "pageToken", value: page)) }
            let l: CourseList = try await get("/courses", q)
            out += l.courses ?? []
            page = l.nextPageToken
            pages += 1
        } while page != nil && pages < 10
        return out
    }

    func courseWork(_ courseID: String) async throws -> [CourseWork] {
        var out: [CourseWork] = []
        var page: String?
        var pages = 0
        repeat {
            var q = [URLQueryItem(name: "pageSize", value: "100"),
                     URLQueryItem(name: "orderBy", value: "dueDate desc")]
            if let page { q.append(URLQueryItem(name: "pageToken", value: page)) }
            let l: CourseWorkList = try await get("/courses/\(courseID)/courseWork", q)
            out += l.courseWork ?? []
            page = l.nextPageToken
            pages += 1
        } while page != nil && pages < 5
        return out
    }

    func submissions(_ courseID: String) async throws -> [Submission] {
        var out: [Submission] = []
        var page: String?
        var pages = 0
        repeat {
            var q = [URLQueryItem(name: "userId", value: "me"),
                     URLQueryItem(name: "pageSize", value: "100")]
            if let page { q.append(URLQueryItem(name: "pageToken", value: page)) }
            let l: SubmissionList = try await get("/courses/\(courseID)/courseWork/-/studentSubmissions", q)
            out += l.studentSubmissions ?? []
            page = l.nextPageToken
            pages += 1
        } while page != nil && pages < 5
        return out
    }

    /// Google says this class doesn't show it to you. (Not when it says that Listy wasn't allowed to look, or asked too often:
    /// then every class would seem to have nothing.)
    static func isHidden(_ error: Error) -> Bool {
        guard let e = error as? HTTPError else { return false }
        let said = e.body.lowercased()
        if e.status == 403, ["scope", "quota", "ratelimit", "rate limit", "service_disabled"].contains(where: { said.contains($0) }) { return false }
        return e.status == 403 || e.status == 404
    }

    func entries(from: Date, to: Date, tz: TimeZone) async throws -> [SourceEntry] {
        let classes = try await courses()
        var out: [SourceEntry] = []
        for c in classes {
            // A class can hide its classwork, and the others go on. Anything else (no internet, too many requests) fails the
            // whole read, so what's there from last time stays: half a list would look like all there is.
            let work: [CourseWork]
            do {
                work = try await courseWork(c.id)
            } catch where Self.isHidden(error) {
                continue
            }
            var subs: [Submission] = []
            do {
                subs = try await submissions(c.id)
            } catch where Self.isHidden(error) {}
            var turnedIn = Set<String>()
            for s in subs where s.state == "TURNED_IN" || s.state == "RETURNED" {
                if let id = s.courseWorkId { turnedIn.insert(id) }
            }
            let course = CourseCode.guess(c.name)
            for w in work {
                guard let due = Self.dueDate(w.dueDate, w.dueTime, tz: tz) else {
                    // Classwork with no due date: kept for the "No due date" list unless you've turned it in.
                    if (w.state ?? "PUBLISHED") == "PUBLISHED", !turnedIn.contains(w.id) {
                        var e = SourceEntry(id: "classroom:\(c.id):\(w.id)", source: .classroom, title: w.title ?? "Untitled", start: Date())
                        e.undated = true
                        e.course = course
                        e.kind = Self.kind(w)
                        e.webURL = w.alternateLink.flatMap { URL(string: $0) }
                        e.detail = [c.name, c.section].compactMap { $0 }.joined(separator: " · ")
                        out.append(e)
                    }
                    continue
                }
                guard due.date >= from, due.date <= to else { continue }
                var e = SourceEntry(id: "classroom:\(c.id):\(w.id)", source: .classroom, title: w.title ?? "Untitled", start: due.date)
                e.allDay = due.allDay
                e.course = course
                e.kind = Self.kind(w)
                e.webURL = w.alternateLink.flatMap { URL(string: $0) }
                e.detail = [c.name, c.section].compactMap { $0 }.joined(separator: " · ")
                e.done = turnedIn.contains(w.id)
                if e.done { e.note = "Turned in" }
                out.append(e)
            }
        }
        return out
    }

    /// Classroom sends due dates and times in UTC. With no time, the item is treated as due that day (all day).
    static func dueDate(_ d: DateParts?, _ t: TimeParts?, tz: TimeZone) -> FoundDate? {
        guard let d, let y = d.year, let m = d.month, let day = d.day else { return nil }
        var cal = Calendar(identifier: .gregorian)
        if let t {
            cal.timeZone = TimeZone(identifier: "UTC") ?? .current
            guard let date = cal.date(from: DateComponents(year: y, month: m, day: day, hour: t.hours ?? 0, minute: t.minutes ?? 0)) else { return nil }
            return FoundDate(date: date, allDay: false)
        }
        cal.timeZone = tz
        guard let date = cal.date(from: DateComponents(year: y, month: m, day: day)) else { return nil }
        return FoundDate(date: date, allDay: true)
    }

    static func kind(_ w: CourseWork) -> String {
        let t = (w.title ?? "").lowercased()
        if Stations.saysExam(t) { return "Exam" }
        if t.contains("quiz") { return "Quiz" }
        switch w.workType {
        case "SHORT_ANSWER_QUESTION", "MULTIPLE_CHOICE_QUESTION": return "Question"
        default: return "Assignment"
        }
    }
}
