import Foundation

// MARK: - What Exam Prep and the "No due date" list are made of

/// An announcement or email about a course.
struct NewsItem: Identifiable, Hashable {
    let id: String
    let course: String?
    let title: String
    /// Plain text, never HTML. Shown as text only.
    let text: String
    let posted: Date?
    let url: URL?
    /// "AnimoSpace" or "Gmail"
    let from: String
}

/// A course file: lecture slides, a reviewer, a reading.
struct StudyFile: Identifiable, Hashable {
    let id: String
    let course: String?
    let name: String
    /// The module it's in, if any.
    let module: String?
    /// AnimoSpace's file record, which gives the download link when asked.
    let apiURL: URL?
    /// A link that downloads the file directly (attachments).
    let directURL: URL?
    /// The file's page in AnimoSpace.
    let pageURL: URL?
    let updated: Date?
}

/// A lecture recording: Zoom, Microsoft Stream/Teams, YouTube, Google Drive, Panopto, Kaltura or AnimoSpace media.
struct Recording: Identifiable, Hashable {
    let id: String
    let course: String?
    let title: String
    let url: URL
    let kind: String
    let date: Date?
}

/// Quiz facts from AnimoSpace.
struct QuizInfo: Hashable {
    let id: String
    let course: String?
    let title: String
    let due: Date?
    let timeLimit: Int?
    let questions: Int?
    let attempts: Int?
    let points: Double?
    let details: String
    let url: URL?
}

/// Everything read from one course.
struct CourseLibrary: Identifiable, Hashable {
    let id: String
    let code: String
    let name: String
    var news: [NewsItem] = []
    var files: [StudyFile] = []
    var recordings: [Recording] = []
    var quizzes: [QuizInfo] = []
    /// Plain-text descriptions of assignments, by their AnimoSpace link.
    var descriptions: [String: String] = [:]
}

// MARK: - Reading AnimoSpace

enum CanvasReader {
    struct Course: Decodable {
        let id: CanvasClient.FlexID
        let name: String?
        let course_code: String?
    }

    struct Submission: Decodable {
        let workflow_state: String?
        let submitted_at: String?
    }

    struct Assignment: Decodable {
        let id: CanvasClient.FlexID
        let name: String?
        let due_at: String?
        let lock_at: String?
        let html_url: String?
        let description: String?
        let published: Bool?
        let is_quiz_assignment: Bool?
        let submission_types: [String]?
        let submission: Submission?
    }

    struct Quiz: Decodable {
        let id: CanvasClient.FlexID
        let title: String?
        let due_at: String?
        let lock_at: String?
        let time_limit: Int?
        let question_count: Int?
        let allowed_attempts: Int?
        let points_possible: Double?
        let description: String?
        let html_url: String?
        let quiz_type: String?
        let published: Bool?
    }

    struct FileRef: Decodable {
        let id: CanvasClient.FlexID?
        let display_name: String?
        let filename: String?
        let url: String?
        let updated_at: String?
    }

    struct Announcement: Decodable {
        let id: CanvasClient.FlexID
        let title: String?
        let message: String?
        let posted_at: String?
        let html_url: String?
        let context_code: String?
        let attachments: [FileRef]?
    }

    struct ModuleItem: Decodable {
        let id: CanvasClient.FlexID
        let title: String?
        let type: String?
        let html_url: String?
        let url: String?
        let external_url: String?
    }

    struct Module: Decodable {
        let id: CanvasClient.FlexID
        let name: String?
        let items: [ModuleItem]?
    }

    struct Media: Decodable {
        let media_id: String?
        let title: String?
        let user_entered_title: String?
        let created_at: String?
    }

    struct Result {
        var courses: [CourseLibrary] = []
        var undated: [SourceEntry] = []
        var problems: [String] = []
    }

    /// One part of a course. What a course hides from students is empty. No internet, too many requests or a sign-in that just
    /// ended isn't: then what was read before stays, and it's all tried again. When AnimoSpace itself has a problem with a
    /// part, only one that's `needed` stops the rest.
    static func part<T>(needed: Bool = false, _ read: () async throws -> [T]) async throws -> [T] {
        do {
            return try await read()
        } catch let e as HTTPError {
            let over = e.status == 401 && e.body.contains("unauthenticated")
            let broken = needed && e.status >= 500
            if e.isTooMuch || over || broken { throw e }
            return []
        } catch is DecodingError {
            return []
        }
    }

    /// Reads every active course. Only GET requests. Parts a course hides from students are skipped quietly.
    static func read(client: CanvasClient, now: Date = Date()) async throws -> Result {
        let courses = try await client.getAll(Course.self, path: "api/v1/courses", query: [
            URLQueryItem(name: "enrollment_state", value: "active")
        ])
        var out = Result()
        var byContext: [String: Int] = [:]
        for c in courses {
            guard let name = c.name else { continue }
            let code = CourseCode.fromCanvas(c.course_code) ?? CourseCode.fromCanvas(name) ?? (c.course_code ?? name)
            var lib = CourseLibrary(id: c.id.value, code: code, name: name)

            // (What you have to do: when it can't be read, that's never "nothing".)
            let work = try await part(needed: true) {
                try await client.getAll(Assignment.self, path: "api/v1/courses/\(c.id.value)/assignments",
                                        query: [URLQueryItem(name: "include[]", value: "submission")])
            }
            for a in work {
                let desc = HTMLText.plain(a.description ?? "")
                if let u = a.html_url, !desc.isEmpty { lib.descriptions[u] = desc }
                collectLinks(from: a.description ?? "", course: code, title: a.name ?? "Assignment", date: nil, into: &lib, base: client.base)
                if let e = undatedEntry(a, course: code, courseName: name, now: now) { out.undated.append(e) }
            }
            let quizzes = try await part { try await client.getAll(Quiz.self, path: "api/v1/courses/\(c.id.value)/quizzes", query: []) }
            for q in quizzes where q.published != false {
                let details = HTMLText.plain(q.description ?? "")
                lib.quizzes.append(QuizInfo(id: q.id.value, course: code, title: q.title ?? "Quiz", due: ISO.parse(q.due_at),
                                            timeLimit: q.time_limit, questions: q.question_count, attempts: q.allowed_attempts,
                                            points: q.points_possible, details: details, url: q.html_url.flatMap { URL(string: $0) }))
                collectLinks(from: q.description ?? "", course: code, title: q.title ?? "Quiz", date: nil, into: &lib, base: client.base)
                // Practice quizzes have no due date and aren't in the assignment list.
                if q.quiz_type == "practice_quiz", q.due_at == nil, !isLocked(q.lock_at, now: now) {
                    var e = SourceEntry(id: "canvas:quiz:\(q.id.value)", source: .canvas, title: q.title ?? "Practice quiz", start: now)
                    e.undated = true
                    e.kind = "Quiz"
                    e.course = code
                    e.detail = name
                    e.note = "Practice quiz"
                    e.canvasURL = q.html_url.flatMap { URL(string: $0) }
                    e.webURL = e.canvasURL
                    out.undated.append(e)
                }
            }
            let modules = try await part {
                try await client.getAll(Module.self, path: "api/v1/courses/\(c.id.value)/modules", query: [URLQueryItem(name: "include[]", value: "items")])
            }
            for m in modules {
                for item in m.items ?? [] {
                    let title = item.title ?? "Untitled"
                    switch item.type {
                    case "File":
                        lib.files.append(StudyFile(id: "file:\(c.id.value):\(item.id.value)", course: code, name: title, module: m.name,
                                                   apiURL: item.url.flatMap { URL(string: $0) }, directURL: nil,
                                                   pageURL: item.html_url.flatMap { URL(string: $0) }, updated: nil))
                    case "ExternalUrl", "ExternalTool":
                        if let s = item.external_url, let u = URL(string: s) {
                            if let kind = Recordings.kind(of: u) {
                                lib.recordings.append(Recording(id: "rec:\(item.id.value)", course: code, title: title, url: u, kind: kind, date: nil))
                            } else if Recordings.soundsLikeRecording(title) {
                                lib.recordings.append(Recording(id: "rec:\(item.id.value)", course: code, title: title, url: u, kind: "Recording", date: nil))
                            }
                        }
                    default:
                        break
                    }
                }
            }
            let media = try await part { try await client.getAll(Media.self, path: "api/v1/courses/\(c.id.value)/media_objects", query: []) }
            for m in media {
                guard let id = m.media_id, let u = URL(string: "media_objects/\(id)", relativeTo: client.base)?.absoluteURL else { continue }
                lib.recordings.append(Recording(id: "media:\(id)", course: code, title: m.user_entered_title ?? m.title ?? "Recording",
                                                url: u, kind: "AnimoSpace media", date: ISO.parse(m.created_at)))
            }
            byContext["course_\(c.id.value)"] = out.courses.count
            out.courses.append(lib)
        }

        // Announcements for every course at once, from the last five months.
        if !byContext.isEmpty {
            let dates = [URLQueryItem(name: "start_date", value: ISO.string(now.addingTimeInterval(-150 * 86_400))),
                         URLQueryItem(name: "end_date", value: ISO.string(now.addingTimeInterval(86_400)))]
            do {
                let list = try await announcements(of: byContext.keys.sorted()) { (codes: [String]) async throws -> [Announcement] in
                    let asked = codes.map { URLQueryItem(name: "context_codes[]", value: $0) } + dates
                    return try await client.getAll(Announcement.self, path: "api/v1/announcements", query: asked)
                }
                for a in list {
                    guard let ctx = a.context_code, let i = byContext[ctx] else { continue }
                    let code = out.courses[i].code
                    let posted = ISO.parse(a.posted_at)
                    out.courses[i].news.append(NewsItem(id: "ann:\(a.id.value)", course: code, title: a.title ?? "Announcement",
                                                        text: HTMLText.plain(a.message ?? ""), posted: posted,
                                                        url: a.html_url.flatMap { URL(string: $0) }, from: "AnimoSpace"))
                    for f in a.attachments ?? [] {
                        guard let name = f.display_name ?? f.filename else { continue }
                        out.courses[i].files.append(StudyFile(id: "att:\(f.id?.value ?? name)", course: code, name: name,
                                                              module: "Announcement: \(a.title ?? "")", apiURL: nil,
                                                              directURL: f.url.flatMap { URL(string: $0) }, pageURL: nil,
                                                              updated: ISO.parse(f.updated_at) ?? posted))
                    }
                    collectLinks(from: a.message ?? "", course: code, title: a.title ?? "Announcement", date: posted, into: &out.courses[i], base: client.base)
                }
            } catch let e as HTTPError {
                out.problems.append("Announcements: \(e.localizedDescription)")
            } catch let e as DecodingError {
                out.problems.append("Announcements: \(e.localizedDescription)")
            }
        }
        for i in out.courses.indices {
            out.courses[i].files = dedupe(out.courses[i].files) { $0.apiURL?.absoluteString ?? $0.directURL?.absoluteString ?? $0.id }
            out.courses[i].recordings = dedupe(out.courses[i].recordings) { $0.url.absoluteString }
            out.courses[i].news.sort { ($0.posted ?? .distantPast) > ($1.posted ?? .distantPast) }
        }
        return out
    }

    /// Every course's announcements in one go. AnimoSpace refuses them all when one course hides its own: then each course is
    /// asked by itself.
    static func announcements<T>(of courses: [String], read: ([String]) async throws -> [T]) async throws -> [T] {
        do {
            return try await read(courses)
        } catch let e as HTTPError where courses.count > 1 && (e.isRefused || e.status == 404) {
            var all: [T] = []
            for c in courses { all += try await part { try await read([c]) } }
            return all
        }
    }

    static func isLocked(_ lockAt: String?, now: Date) -> Bool {
        guard let d = ISO.parse(lockAt) else { return false }
        return d < now
    }

    /// An assignment with no due date that you haven't turned in, isn't closed, and counts for something.
    static func undatedEntry(_ a: Assignment, course: String, courseName: String, now: Date) -> SourceEntry? {
        guard a.due_at == nil, a.published != false, !isLocked(a.lock_at, now: now) else { return nil }
        let types = a.submission_types ?? []
        if types.contains("not_graded") { return nil }
        let state = a.submission?.workflow_state ?? "unsubmitted"
        guard state == "unsubmitted", a.submission?.submitted_at == nil else { return nil }
        var e = SourceEntry(id: "canvas:assignment:\(a.id.value)", source: .canvas, title: a.name ?? "Untitled", start: now)
        e.undated = true
        e.course = course
        e.detail = courseName
        if a.is_quiz_assignment == true || types.contains("online_quiz") {
            e.kind = "Quiz"
        } else if types.contains("discussion_topic") {
            e.kind = "Discussion"
        } else {
            e.kind = "Assignment"
        }
        e.canvasURL = a.html_url.flatMap { URL(string: $0) }
        e.webURL = e.canvasURL
        let text = HTMLText.plain(a.description ?? "")
        if !text.isEmpty { e.note = String(text.prefix(400)) }
        return e
    }

    /// Recordings and course files linked from an announcement or a description.
    static func collectLinks(from html: String, course: String, title: String, date: Date?, into lib: inout CourseLibrary, base: URL) {
        for link in HTMLText.links(html) {
            guard let u = URL(string: link.url, relativeTo: base)?.absoluteURL, u.scheme == "https" else { continue }
            if let kind = Recordings.kind(of: u) {
                let name = link.text.isEmpty || link.text == link.url ? title : link.text
                lib.recordings.append(Recording(id: "link:\(u.absoluteString)", course: course, title: name, url: u, kind: kind, date: date))
            } else if let api = CanvasFiles.apiURL(for: u, base: base) {
                let name = link.text.isEmpty ? "File from “\(title)”" : link.text
                lib.files.append(StudyFile(id: "linked:\(api.absoluteString)", course: course, name: name, module: title,
                                           apiURL: api, directURL: nil, pageURL: u, updated: date))
            }
        }
    }

    static func dedupe<T>(_ list: [T], key: (T) -> String) -> [T] {
        var seen = Set<String>()
        return list.filter { seen.insert(key($0)).inserted }
    }
}

// MARK: - Recognising recordings and files

enum Recordings {
    /// The kind of recording a link is, or nil if it isn't one.
    static func kind(of url: URL) -> String? {
        let host = (url.host ?? "").lowercased()
        let path = url.path.lowercased()
        if host.hasSuffix("zoom.us") && (path.contains("/rec/") || path.contains("/recording")) { return "Zoom recording" }
        if host.hasSuffix("microsoftstream.com") { return "Microsoft Stream" }
        if host.hasSuffix("sharepoint.com") && (path.contains("/:v:/") || path.contains("stream.aspx") || path.hasSuffix(".mp4")) { return "Microsoft Stream" }
        if host == "youtu.be" || host.hasSuffix("youtube.com") { return "YouTube" }
        if host.hasSuffix("vimeo.com") { return "Vimeo" }
        if host.hasSuffix("loom.com") { return "Loom" }
        if host.contains("panopto") { return "Panopto" }
        if host.contains("kaltura") { return "Kaltura" }
        if host == "drive.google.com" && (path.contains("/file/") || path.contains("/open")) {
            return url.absoluteString.lowercased().contains("video") ? "Google Drive video" : nil
        }
        if path.contains("/media_objects/") || path.contains("/media_attachments/") { return "AnimoSpace media" }
        if [".mp4", ".mov", ".m4v", ".webm"].contains(where: { path.hasSuffix($0) }) { return "Video file" }
        return nil
    }

    static func soundsLikeRecording(_ title: String) -> Bool {
        let t = title.lowercased()
        return ["recording", "recorded", "lecture video", "video lecture", "zoom", "playback"].contains { t.contains($0) }
    }
}

enum CanvasFiles {
    /// Turns a course file link (…/courses/12/files/345…) into AnimoSpace's file record address.
    static func apiURL(for u: URL, base: URL) -> URL? {
        guard u.host == base.host, let g = u.path.firstGroups(#"/courses/(\d+)/files/(\d+)"#), let c = g[1], let f = g[2] else { return nil }
        return URL(string: "api/v1/courses/\(c)/files/\(f)", relativeTo: base)?.absoluteURL
    }
}

// MARK: - HTML to plain text

/// Announcements and descriptions arrive as HTML. They're turned into plain text and only ever shown as text.
enum HTMLText {
    static func plain(_ html: String) -> String {
        guard !html.isEmpty else { return "" }
        var s = html
        for tag in ["</p>", "<br>", "<br/>", "<br />", "</li>", "</div>", "</h1>", "</h2>", "</h3>", "</h4>", "</tr>"] {
            s = s.replacingOccurrences(of: tag, with: "\n", options: .caseInsensitive)
        }
        s = s.replacingOccurrences(of: "<li[^>]*>", with: "• ", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<(script|style)[^>]*>[\\s\\S]*?</\\1>", with: "", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let entities = ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&rsquo;": "’", "&lsquo;": "‘",
                        "&ldquo;": "“", "&rdquo;": "”", "&ndash;": "–", "&mdash;": "—", "&hellip;": "…"]
        for (k, v) in entities { s = s.replacingOccurrences(of: k, with: v) }
        let lines = s.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        var out: [String] = []
        for l in lines where !(l.isEmpty && (out.last?.isEmpty ?? true)) { out.append(l) }
        return out.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    struct Link: Hashable {
        let url: String
        let text: String
    }

    static func links(_ html: String) -> [Link] {
        guard let re = try? NSRegularExpression(pattern: #"<a\s[^>]*href\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)</a>"#, options: [.caseInsensitive]) else { return [] }
        let ns = html as NSString
        return re.matches(in: html, range: NSRange(location: 0, length: ns.length)).map { m in
            let url = ns.substring(with: m.range(at: 1)).replacingOccurrences(of: "&amp;", with: "&")
            let text = plain(ns.substring(with: m.range(at: 2)))
            return Link(url: url, text: text)
        }
    }
}

// MARK: - Keeping what was read (in memory only)

/// What was last read from AnimoSpace. Kept in memory only, so nothing about your courses is written to disk
/// except the Exam Prep files you choose to download.
@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var courses: [CourseLibrary] = []
    @Published private(set) var undated: [SourceEntry] = []
    @Published private(set) var updated: Date?
    @Published private(set) var loading = false
    @Published private(set) var problem: String?

    /// The course a task is from. Two can have the same code (one you're taking again), so its link says which, also when that
    /// one hasn't been read.
    func library(for g: DeadlineGroup) -> CourseLibrary? {
        let ids = g.entries.compactMap { e in e.canvasURL.flatMap { $0.path.firstGroups(#"/courses/(\d+)"#)?[1] } }
        if let same = courses.first(where: { ids.contains($0.id) }) { return same }
        guard ids.isEmpty, let code = g.course else { return nil }
        return courses.first { $0.code == code }
    }

    /// Reads AnimoSpace again if it's been more than three hours, or right away when asked.
    func refresh(session: CanvasSession, force: Bool = false) async {
        guard !session.demo else { return }
        if !force, let updated, Date().timeIntervalSince(updated) < 3 * 3600 { return }
        guard !loading, let client = session.client() else { return }
        loading = true
        defer { loading = false }
        // (Signed out meanwhile, or signed in as someone else: it isn't kept.)
        let asked = session.cookies
        do {
            let r = try await CanvasReader.read(client: client)
            guard session.cookies == asked else { return }
            courses = r.courses
            undated = r.undated
            updated = Date()
            problem = r.problems.first
        } catch let e as HTTPError where e.isRefused {
            guard session.cookies == asked else { return }
            problem = "AnimoSpace signed you out. Sign in again in Connections."
            await session.verify()
        } catch {
            guard session.cookies == asked else { return }
            problem = error.localizedDescription
        }
    }

    /// Demo and tests.
    func load(courses: [CourseLibrary], undated: [SourceEntry]) {
        self.courses = courses
        self.undated = undated
        updated = Date()
    }

    func clear() {
        courses = []
        undated = []
        updated = nil
        problem = nil
    }
}
