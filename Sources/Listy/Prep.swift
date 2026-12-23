import Foundation
import AppKit

/// Everything gathered for one quiz or exam.
struct PrepPack {
    let group: DeadlineGroup
    let quiz: QuizInfo?
    /// "Time limit: 60 minutes", "40 questions", "1 attempt", "50 points".
    let details: [String]
    /// Lines that say what's covered.
    let coverage: [String]
    let news: [NewsItem]
    let files: [StudyFile]
    let otherFiles: [StudyFile]
    let recordings: [Recording]
    let reviewFrom: Date?

    var id: String { group.taskKey }
    var hasMaterials: Bool { !news.isEmpty || !files.isEmpty || !recordings.isEmpty || !coverage.isEmpty }
}

enum PrepBuilder {
    static let examWords = ["exam", "midterm", "midterms", "final", "finals", "quiz", "test", "assessment", "long test"]
    static let coverageWords = ["coverage", "covers", "covered", "cover:", "scope", "chapter", "chapters", "module", "modules",
                                "topics", "lesson", "lessons", "reviewer", "review", "include", "includes", "sections", "units"]
    static let stop: Set<String> = ["the", "a", "an", "and", "or", "of", "for", "to", "in", "on", "at", "by", "with", "your",
                                    "due", "submission", "assignment", "activity", "online", "class", "term", "1st", "2nd", "3rd"]

    /// Distinctive words of a quiz or exam title, plus "quiz 4"-style pairs.
    static func keywords(_ title: String) -> [String] {
        let lower = title.lowercased()
        let words = lower.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        var keys: [String] = []
        for (i, w) in words.enumerated() where !stop.contains(w) && (w.count > 2 || Int(w) != nil) {
            if Int(w) != nil {
                if i > 0, !stop.contains(words[i - 1]) { keys.append(words[i - 1] + " " + w) }
                continue
            }
            keys.append(w)
        }
        var seen = Set<String>()
        return keys.filter { seen.insert($0).inserted }
    }

    /// How strongly a piece of text is about this quiz or exam.
    static func relevance(_ text: String, keys: [String]) -> Int {
        let t = " " + text.lowercased() + " "
        var score = 0
        for k in keys {
            guard t.contains(k) else { continue }
            score += k.contains(" ") ? 4 : (examWords.contains(k) ? 2 : 3)
        }
        if coverageWords.contains(where: { t.contains($0) }) { score += 1 }
        return score
    }

    /// Lines that say what a quiz or exam covers.
    /// Words that mark a sentence as saying what's covered (narrower than `coverageWords`, which only ranks news).
    static let coverageLineWords = ["coverage", "covers", "covered", "cover:", "scope", "chapter", "topics", "lesson",
                                    "sections", "units", "reviewer", "include"]

    /// Sentences that say what a quiz or exam covers. Lines about recordings are left for the Recordings list.
    static func coverage(in text: String) -> [String] {
        text.components(separatedBy: .newlines)
            .flatMap { line in
                line.replacingOccurrences(of: #"([.!?])\s+(?=[A-Z])"#, with: "$1\n", options: .regularExpression)
                    .components(separatedBy: "\n")
            }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { line in
                let l = line.lowercased()
                return line.count >= 8 && line.count <= 400 && !l.contains("recording")
                    && coverageLineWords.contains { l.contains($0) }
            }
    }

    /// Drops lines that say the same thing twice ("Coverage: Chapters 5 and 6…" from the quiz and from an announcement),
    /// keeping the fuller one.
    static func dedupe(_ lines: [String]) -> [String] {
        func key(_ s: String) -> String { String(s.lowercased().filter { $0.isLetter || $0.isNumber }.prefix(18)) }
        var kept: [String] = []
        for line in lines {
            if let i = kept.firstIndex(where: { key($0) == key(line) }) {
                if line.count > kept[i].count { kept[i] = line }
            } else {
                kept.append(line)
            }
        }
        return kept
    }

    static func details(_ q: QuizInfo?) -> [String] {
        guard let q else { return [] }
        var out: [String] = []
        if let t = q.timeLimit, t > 0 { out.append("Time limit: \(t) minutes") }
        if let n = q.questions, n > 0 { out.append(n == 1 ? "1 question" : "\(n) questions") }
        if let a = q.attempts {
            if a < 0 { out.append("Unlimited attempts") } else if a > 0 { out.append(a == 1 ? "1 attempt" : "\(a) attempts") }
        }
        if let p = q.points, p > 0 {
            let pts = p.rounded() == p ? String(Int(p)) : String(format: "%.1f", p)
            out.append("\(pts) points")
        }
        return out
    }

    /// The AnimoSpace quiz that matches a ticket: the same link, or the same title.
    static func matchQuiz(_ g: DeadlineGroup, in quizzes: [QuizInfo]) -> QuizInfo? {
        let links = g.entries.compactMap { $0.canvasURL?.absoluteString ?? $0.webURL?.absoluteString }
        if let q = quizzes.first(where: { q in links.contains { l in q.url.map { l.hasPrefix($0.absoluteString) } ?? false } }) {
            return q
        }
        // (Quiz 4's details are no use for Quiz 3.)
        return quizzes.filter { Grouper.sameNumber($0.title, g.title) != false }
            .max { Grouper.similarity($0.title, g.title) < Grouper.similarity($1.title, g.title) }
            .flatMap { Grouper.similarity($0.title, g.title) >= 0.6 ? $0 : nil }
    }

    static func build(group g: DeadlineGroup, library: CourseLibrary?, mail: [SourceEntry], headsUpDays: Int,
                      cal: Calendar, now: Date = Date()) -> PrepPack {
        let keys = keywords(g.title)
        let quiz = library.flatMap { matchQuiz(g, in: $0.quizzes) }
        let due = g.start
        let since = due.addingTimeInterval(-60 * 86_400)

        // News: announcements and emails about this course that mention it, from the two months before.
        var scored: [(NewsItem, Int)] = []
        for n in library?.news ?? [] where (n.posted ?? now) >= since {
            let s = relevance(n.title + "\n" + n.text, keys: keys)
            if s >= 3 { scored.append((n, s)) }
        }
        for m in mail where m.source == .gmail && (m.course == g.course || relevance(m.title, keys: keys) >= 4) {
            let item = NewsItem(id: m.id, course: m.course, title: m.title, text: m.note ?? m.detail ?? "", posted: m.start, url: m.webURL, from: "Gmail")
            scored.append((item, relevance(m.title + " " + (m.note ?? ""), keys: keys) + (m.course == g.course ? 2 : 0)))
        }
        let news = scored.sorted { a, b in a.1 != b.1 ? a.1 > b.1 : (a.0.posted ?? .distantPast) > (b.0.posted ?? .distantPast) }
            .prefix(8).map { $0.0 }

        // Coverage: from the quiz's own instructions, the assignment description, and the news above.
        var coverageLines: [String] = []
        if let q = quiz { coverageLines += coverage(in: q.details) }
        for e in g.entries {
            if let u = e.canvasURL?.absoluteString, let d = library?.descriptions[u] { coverageLines += coverage(in: d) }
        }
        for n in news { coverageLines += coverage(in: n.text) }
        coverageLines = Array(dedupe(coverageLines).prefix(6))

        // Files: reviewers and anything named like this quiz or exam first, then recent lecture files.
        let fileWords = ["reviewer", "review", "coverage", "practice", "sample", "lecture", "slides", "notes", "module", "chapter", "handout", "reading"]
        let files = library?.files ?? []
        let rankedFiles = files.map { f -> (StudyFile, Int) in
            let text = (f.name + " " + (f.module ?? "")).lowercased()
            var s = relevance(text, keys: keys) * 2
            if text.contains("review") { s += 5 }
            if fileWords.contains(where: { text.contains($0) }) { s += 1 }
            if let u = f.updated, u >= since { s += 1 }
            return (f, s)
        }
        .sorted { $0.1 > $1.1 }
        let picked = rankedFiles.filter { $0.1 >= 2 }.prefix(20).map { $0.0 }
        let pickedIDs = Set(picked.map(\.id))
        let other = files.filter { !pickedIDs.contains($0.id) }

        // Recordings: newest first, ones that mention this quiz or exam on top.
        let recordings = (library?.recordings ?? []).sorted { a, b in
            let ra = relevance(a.title, keys: keys), rb = relevance(b.title, keys: keys)
            if ra != rb { return ra > rb }
            return (a.date ?? .distantPast) > (b.date ?? .distantPast)
        }
        .prefix(12).map { $0 }

        let lead = max(headsUpDays, 1)
        let reviewFrom = cal.date(byAdding: .day, value: -lead, to: cal.startOfDay(for: due))
        return PrepPack(group: g, quiz: quiz, details: details(quiz), coverage: coverageLines, news: news, files: picked,
                        otherFiles: other, recordings: recordings, reviewFrom: reviewFrom)
    }

    /// The one-page prep sheet saved next to the downloaded files (Markdown, readable in any text app).
    static func sheet(_ p: PrepPack, fmt: Fmt, savedFiles: [String], missing: [String] = []) -> String {
        let g = p.group
        var s = "# \(g.title)\n\n"
        s += "- **Course:** \(g.course ?? "—")\n"
        s += "- **When:** \(fmt.string(g.start, g.allDay ? "EEEE, MMMM d" : "EEEE, MMMM d 'at' h:mm a"))\n"
        if let r = p.reviewFrom { s += "- **Start reviewing:** \(fmt.string(r, "EEEE, MMMM d"))\n" }
        for d in p.details { s += "- \(d)\n" }
        if let u = g.entries.compactMap({ $0.canvasURL ?? $0.webURL }).first { s += "- **Link:** \(u.absoluteString)\n" }
        if !p.coverage.isEmpty {
            s += "\n## What's covered\n\n"
            for c in p.coverage { s += "- \(c)\n" }
        }
        if !p.news.isEmpty {
            s += "\n## News\n"
            for n in p.news {
                let when = n.posted.map { fmt.string($0, "MMM d") } ?? ""
                s += "\n### \(n.title)\n_\(n.from)\(when.isEmpty ? "" : " · " + when)_\n\n"
                s += String(n.text.prefix(1200)) + (n.text.count > 1200 ? "…" : "") + "\n"
                if let u = n.url { s += "\n\(u.absoluteString)\n" }
            }
        }
        if !p.recordings.isEmpty {
            s += "\n## Recordings\n\n"
            for r in p.recordings { s += "- [\(r.title)](\(r.url.absoluteString)) · \(r.kind)\n" }
        }
        if !savedFiles.isEmpty {
            s += "\n## Files in this folder\n\n"
            for f in savedFiles { s += "- \(f)\n" }
        }
        if !missing.isEmpty {
            s += "\n## Not here yet\n\nThese couldn't be downloaded. Try again on the Exam Prep page, or open them in AnimoSpace.\n\n"
            for f in missing { s += "- \(f)\n" }
        }
        s += "\n---\nMade by Listy on this Mac from your AnimoSpace\(p.news.contains { $0.from == "Gmail" } ? " and Gmail" : "").\n"
        return s
    }
}

// MARK: - Downloading a prep pack

/// Saves a prep pack's files and its prep sheet into a folder on this Mac (or your iCloud Drive). Nothing goes anywhere else.
@MainActor
final class PrepDownloader: ObservableObject {
    struct Job: Equatable {
        var done = 0
        var total = 0
        var finished = false
        var folder: URL?
        var problems: [String] = []
    }

    @Published private(set) var jobs: [String: Job] = [:]
    /// What each pack's files are called in its folder, for the ones that were downloaded since Listy opened.
    private var here: [String: [String: String]] = [:]

    struct FileInfo: Decodable {
        let display_name: String?
        let filename: String?
        let url: String?
    }

    func folder(for p: PrepPack, fmt: Fmt) -> URL {
        let course = Storage.safeName(p.group.course ?? "Other")
        let title = Storage.safeName(p.group.title) + " (" + fmt.string(p.group.start, "MMM d") + ")"
        return Storage.prepFolder.appendingPathComponent(course, isDirectory: true).appendingPathComponent(title, isDirectory: true)
    }

    /// With `onlyMissing`, the files that are there already are left alone. (You may have written on them.)
    func download(_ p: PrepPack, session: CanvasSession, fmt: Fmt, onlyMissing: Bool = false) async {
        let dir = folder(for: p, fmt: fmt)
        var job = Job(done: 0, total: p.files.count, finished: false, folder: dir)
        jobs[p.id] = job
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            job.problems.append("Couldn't make the folder: \(error.localizedDescription)")
            job.finished = true
            jobs[p.id] = job
            return
        }
        var saved: [String] = [], missing: [String] = []
        // (Two files with one name are never mixed up: the names that are kept are taken from the start.)
        let kept = onlyMissing ? (here[p.id] ?? [:]).filter { FileManager.default.fileExists(atPath: dir.appendingPathComponent($0.value).path) } : [:]
        here[p.id] = kept
        let client = session.client()
        for f in p.files {
            do {
                if let name = kept[f.id] {
                    saved.append(name)
                } else {
                    let name = try await save(f, to: dir, client: client, beside: saved + kept.values)
                    saved.append(name)
                    here[p.id, default: [:]][f.id] = name
                }
            } catch {
                missing.append(f.name)
                job.problems.append("\(f.name): \(error.localizedDescription)")
            }
            job.done += 1
            jobs[p.id] = job
        }
        // (With none of its files here, it isn't ready: without the sheet, it's tried again later.)
        if p.files.isEmpty || !saved.isEmpty {
            let sheet = PrepBuilder.sheet(p, fmt: fmt, savedFiles: saved, missing: missing)
            let target = dir.appendingPathComponent(Self.sheetName)
            if (try? String(contentsOf: target, encoding: .utf8)) != sheet {
                Self.makeRoom(at: target)
                try? sheet.write(to: target, atomically: true, encoding: .utf8)
            }
        }
        job.finished = true
        jobs[p.id] = job
    }

    static let sheetName = "Prep sheet.md"

    /// A name that no other file of the pack has: two that are called "Notes.pdf" become "Notes.pdf" and "Notes 2.pdf".
    /// (The Mac doesn't tell capitals apart in file names.)
    static func freeName(_ name: String, beside others: [String]) -> String {
        let taken = Set((others + [sheetName]).map { $0.lowercased() })
        guard taken.contains(name.lowercased()) else { return name }
        let ext = (name as NSString).pathExtension, base = (name as NSString).deletingPathExtension
        var n = 2
        while true {
            let next = "\(base) \(n)" + (ext.isEmpty ? "" : "." + ext)
            if !taken.contains(next.lowercased()) { return next }
            n += 1
        }
    }

    /// The file that was there from last time goes to the Trash: you may have written on it.
    static func makeRoom(at target: URL) {
        let fm = FileManager.default
        if fm.fileExists(atPath: target.path) { try? fm.trashItem(at: target, resultingItemURL: nil) }
    }

    /// Downloads one file. AnimoSpace file records are asked for their download link first.
    private func save(_ f: StudyFile, to dir: URL, client: CanvasClient?, beside others: [String]) async throws -> String {
        var link = f.directURL
        var name = f.name
        if link == nil, let api = f.apiURL, let client, client.owns(api) {
            let (data, _) = try await HTTP.data(client.authorized(api))
            let info = try JSONDecoder().decode(FileInfo.self, from: CanvasClient.unguard(data))
            link = info.url.flatMap { URL(string: $0) }
            name = info.display_name ?? info.filename ?? name
        }
        guard let url = link, url.scheme == "https" else { throw AppError.other("No download link. Open it in AnimoSpace instead.") }
        // (Your sign-in goes along only to AnimoSpace itself.)
        var req = URLRequest(url: url)
        if let client, client.owns(url) { req = client.authorized(url) }
        let (tmp, resp) = try await HTTP.session.download(for: req, delegate: SafeRedirects.shared)
        if let h = resp as? HTTPURLResponse, !(200..<300).contains(h.statusCode) {
            throw HTTPError(status: h.statusCode, body: "")
        }
        let safe = Self.freeName(Storage.safeName(name, fallback: "file"), beside: others)
        let target = dir.appendingPathComponent(safe)
        guard !FileManager.default.contentsEqual(atPath: tmp.path, andPath: target.path) else { return safe }
        Self.makeRoom(at: target)
        try FileManager.default.moveItem(at: tmp, to: target)
        return safe
    }
}

// MARK: - Getting packs ready on their own

/// When a quiz or exam enters its review window, its prep pack (files plus Prep sheet.md) is downloaded once, so it's
/// waiting in the Prep folder. Runs after each AnimoSpace read. Turn it off on the Exam Prep page.
@MainActor
enum AutoPrep {
    /// The quizzes and exams whose packs should be ready by now: upcoming, and inside the review window
    /// (the exam heads-up days, at least three).
    static func due(_ exams: [DeadlineGroup], headsUpDays: Int, cal: Calendar, now: Date = Date()) -> [DeadlineGroup] {
        let days = max(headsUpDays, 3)
        return exams.filter { g in
            guard !g.undated, g.start > now,
                  let from = cal.date(byAdding: .day, value: -days, to: cal.startOfDay(for: g.start)) else { return false }
            return now >= from
        }
    }

    /// How often each pack was tried since Listy opened. (The internet may have gone halfway.)
    private static var tries: [String: Int] = [:]

    static func run(exams: [DeadlineGroup], library: LibraryStore, session: CanvasSession, downloader: PrepDownloader,
                    store: ConfigStore, mail: [SourceEntry]) async {
        guard store.config.autoPrep, session.isSignedIn, !session.demo else { return }
        let fmt = Fmt(tz: store.timeZone)
        for g in due(exams, headsUpDays: store.config.examHeadsUpDays, cal: store.calendar) {
            let p = PrepBuilder.build(group: g, library: library.library(for: g.course), mail: mail,
                                      headsUpDays: store.config.examHeadsUpDays, cal: store.calendar)
            guard p.hasMaterials, tries[p.id, default: 0] < 3, downloader.jobs[p.id]?.finished ?? true else { continue }
            let sheet = downloader.folder(for: p, fmt: fmt).appendingPathComponent(PrepDownloader.sheetName)
            // (One that came without some of its files is tried again, for only those.)
            if FileManager.default.fileExists(atPath: sheet.path), downloader.jobs[p.id]?.problems.isEmpty ?? true { continue }
            tries[p.id, default: 0] += 1
            await downloader.download(p, session: session, fmt: fmt, onlyMissing: true)
        }
    }
}
