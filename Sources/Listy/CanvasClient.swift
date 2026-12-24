import Foundation

/// How the app proves who you are to AnimoSpace.
enum CanvasAuth {
    /// A personal access token (schools that allow them).
    case token(String)
    /// Your normal school sign-in, made inside the app. Read-only use of the same API the AnimoSpace website uses.
    case session(cookies: String)
}

extension HTTPError {
    /// AnimoSpace says "403" too when it's been asked too much in a short time.
    var isTooMuch: Bool { status == 429 || body.localizedCaseInsensitiveContains("rate limit") }

    /// It doesn't accept your sign-in, or doesn't let you see this.
    var isRefused: Bool { (status == 401 || status == 403) && !isTooMuch }
}

/// Reads AnimoSpace (Canvas). GET requests only: it never changes anything in Canvas.
struct CanvasClient {
    let base: URL
    let auth: CanvasAuth

    init(base: URL, token: String) {
        self.base = base
        self.auth = .token(token)
    }

    init(base: URL, auth: CanvasAuth) {
        self.base = base
        self.auth = auth
    }

    struct FlexID: Decodable, Hashable {
        let value: String
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let i = try? c.decode(Int.self) { value = String(i) } else { value = try c.decode(String.self) }
        }
    }

    struct Course: Decodable {
        let id: FlexID
        let name: String?
        let course_code: String?
    }

    struct Plannable: Decodable {
        let title: String?
        let name: String?
        let due_at: String?
    }

    struct Submissions: Decodable {
        /// "Submitted", "Excused" or "Graded" when there's nothing left to do. Work that's missing can have a zero already, and
        /// be handed in all the same.
        var over: String?
        enum K: String, CodingKey { case submitted, excused, graded, missing }
        init(from decoder: Decoder) throws {
            // Canvas sends either an object or `false`.
            guard let c = try? decoder.container(keyedBy: K.self) else { return }
            func says(_ k: K) -> Bool { (try? c.decode(Bool.self, forKey: k)) ?? false }
            if says(.submitted) {
                over = "Submitted"
            } else if says(.excused) {
                over = "Excused"
            } else if says(.graded), !says(.missing) {
                over = "Graded"
            }
        }
    }

    struct PlannerItem: Decodable {
        let course_id: FlexID?
        let plannable_id: FlexID?
        let plannable_type: String?
        let plannable_date: String?
        let plannable: Plannable?
        let html_url: String?
        let context_name: String?
        let submissions: Submissions?
    }

    static let kinds: [String: String] = [
        "assignment": "Assignment",
        "quiz": "Quiz",
        "discussion_topic": "Discussion",
        "calendar_event": "Event",
        "planner_note": "To-do",
        "assessment_request": "Peer review"
    ]

    func authorized(_ url: URL) -> URLRequest {
        var r = URLRequest(url: url)
        switch auth {
        case .token(let t):
            r.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization")
        case .session(let cookies):
            r.setValue(cookies, forHTTPHeaderField: "Cookie")
            r.httpShouldHandleCookies = false
        }
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        return r
    }

    /// Canvas puts `while(1);` before JSON when you're signed in through the website, to stop other sites reading it.
    static func unguard(_ d: Data) -> Data {
        let prefix = Data("while(1);".utf8)
        return d.starts(with: prefix) ? d.dropFirst(prefix.count) : d
    }

    /// One object (not a list).
    func getOne<T: Decodable>(_ type: T.Type, path: String, query: [URLQueryItem] = []) async throws -> T {
        guard var comps = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            throw AppError.setup("The Canvas address looks wrong.")
        }
        if !query.isEmpty { comps.queryItems = query }
        guard let url = comps.url else { throw AppError.setup("The Canvas address looks wrong.") }
        let (data, _) = try await HTTP.data(authorized(url))
        return try JSONDecoder().decode(T.self, from: Self.unguard(data))
    }

    func getAll<T: Decodable>(_ type: T.Type, path: String, query: [URLQueryItem]) async throws -> [T] {
        guard var comps = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            throw AppError.setup("The Canvas address looks wrong.")
        }
        comps.queryItems = query + [URLQueryItem(name: "per_page", value: "100")]
        guard let first = comps.url else { throw AppError.setup("The Canvas address looks wrong.") }
        var next: URL? = first
        var out: [T] = []
        var pages = 0
        while let url = next, pages < 20 {
            let (data, resp) = try await HTTP.data(authorized(url))
            out += try JSONDecoder().decode([T].self, from: Self.unguard(data))
            pages += 1
            next = nil
            if let link = resp.value(forHTTPHeaderField: "Link"), let n = Self.nextLink(link), owns(n) {
                next = n
            }
        }
        return out
    }

    /// Whether this address is AnimoSpace itself, over https: the only place your sign-in is ever sent.
    func owns(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.port == base.port && url.host != nil && url.host?.lowercased() == base.host?.lowercased()
    }

    static func nextLink(_ header: String) -> URL? {
        for part in header.components(separatedBy: ",") {
            let segs = part.components(separatedBy: ";")
            guard segs.count >= 2, segs.dropFirst().contains(where: { $0.contains("rel=\"next\"") }) else { continue }
            let u = segs[0].trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
            return URL(string: u)
        }
        return nil
    }

    func entries(from: Date, to: Date) async throws -> [SourceEntry] {
        let courses = (try? await getAll(Course.self, path: "api/v1/courses",
                                         query: [URLQueryItem(name: "enrollment_state", value: "active")])) ?? []
        var codes: [String: String] = [:]
        for c in courses {
            codes[c.id.value] = CourseCode.fromCanvas(c.course_code) ?? CourseCode.fromCanvas(c.name) ?? c.course_code
        }
        let items = try await getAll(PlannerItem.self, path: "api/v1/planner/items", query: [
            URLQueryItem(name: "start_date", value: ISO.string(from)),
            URLQueryItem(name: "end_date", value: ISO.string(to))
        ])
        var out: [SourceEntry] = []
        for item in items {
            guard let type = item.plannable_type, let kind = Self.kinds[type],
                  let date = ISO.parse(item.plannable_date) ?? ISO.parse(item.plannable?.due_at) else { continue }
            let title = item.plannable?.title ?? item.plannable?.name ?? "Untitled"
            let pid = item.plannable_id?.value ?? title
            var e = SourceEntry(id: "canvas:\(type):\(pid)", source: .canvas, title: title, start: date)
            e.kind = kind
            if let h = item.html_url { e.canvasURL = URL(string: h, relativeTo: base)?.absoluteURL }
            e.webURL = e.canvasURL
            e.course = item.course_id.flatMap { codes[$0.value] } ?? CourseCode.fromCanvas(item.context_name)
            e.detail = item.context_name
            if let over = item.submissions?.over {
                e.done = true
                e.note = over
            }
            out.append(e)
        }
        return out
    }

    // MARK: Calendar feed (no token needed)

    static func entries(fromFeed text: String, tz: TimeZone, from: Date, to: Date) -> [SourceEntry] {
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
}
