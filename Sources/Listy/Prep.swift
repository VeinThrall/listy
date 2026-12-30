import Foundation
import AppKit

/// An email about a course.
struct NewsItem: Identifiable, Hashable {
    let id: String
    let course: String?
    let title: String
    /// Plain text, never HTML. Shown as text only.
    let text: String
    let posted: Date?
    let url: URL?
    let from: String
}

/// A lecture recording: Zoom, Microsoft Stream/Teams, YouTube, Google Drive, Panopto, Kaltura or AnimoSpace media.
struct Recording: Identifiable, Hashable {
    let title: String
    let url: URL
    let kind: String

    var id: String { url.absoluteString }
}

/// Everything gathered for one quiz or exam: from its instructions, and from Gmail.
struct PrepPack {
    let group: DeadlineGroup
    /// Lines that say what's covered.
    let coverage: [String]
    let news: [NewsItem]
    let recordings: [Recording]
    let reviewFrom: Date?

    var id: String { group.taskKey }
    var hasMaterials: Bool { !news.isEmpty || !recordings.isEmpty || !coverage.isEmpty }
}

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
        return ["recording", "recorded", "lecture video", "video lecture", "playback"].contains { t.contains($0) }
    }

    /// The recordings a text links to. AnimoSpace writes a link as "[Week 9 class] (https://…)"; others are just the address.
    static func found(in text: String) -> [Recording] {
        // (A name has an end: looked for without one, a page of brackets takes minutes.)
        let pattern = #"(?:\[([^\]\n]{1,300})\]\s?\()?(https://[^\s<>\])"]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let whole = NSRange(text.startIndex..., in: text)
        var seen = Set<URL>()
        return regex.matches(in: text, range: whole).compactMap { m in
            guard let r = Range(m.range(at: 2), in: text) else { return nil }
            // (A full stop after the address ends the sentence, not the link.)
            var address = text[r]
            while let last = address.last, ".,;:!?".contains(last) { address.removeLast() }
            guard let url = URL(string: String(address)) else { return nil }
            let name = Range(m.range(at: 1), in: text).map { String(text[$0]).trimmed }
            guard let what = kind(of: url) ?? (soundsLikeRecording(name ?? "") ? "Recording" : nil), seen.insert(url).inserted else { return nil }
            return Recording(title: name.flatMap { $0.isEmpty || $0.hasPrefix("http") ? nil : $0 } ?? what, url: url, kind: what)
        }
    }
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

    /// Drops lines that say the same thing twice ("Coverage: Chapters 5 and 6…" from the quiz and from an email),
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

    static func build(group g: DeadlineGroup, mail: [SourceEntry], headsUpDays: Int, cal: Calendar) -> PrepPack {
        let keys = keywords(g.title)
        let due = g.start

        // News: emails about this course, or that mention the quiz or exam, from the two months before.
        let since = due.addingTimeInterval(-60 * 86_400)
        let scored: [(NewsItem, Int)] = mail.compactMap { m in
            guard m.source == .gmail, m.start >= since else { return nil }
            let sameCourse = m.course != nil && m.course == g.course
            guard sameCourse || relevance(m.title, keys: keys) >= 4 else { return nil }
            let item = NewsItem(id: m.id, course: m.course, title: m.title, text: m.note ?? m.detail ?? "", posted: m.sent, url: m.webURL, from: "Gmail")
            return (item, relevance(m.title + " " + (m.note ?? ""), keys: keys) + (sameCourse ? 2 : 0))
        }
        let news = scored.sorted { a, b in a.1 != b.1 ? a.1 > b.1 : (a.0.posted ?? .distantPast) > (b.0.posted ?? .distantPast) }
            .prefix(8).map { $0.0 }

        // What's covered, and recordings: from its own instructions first, then from the news.
        let texts = g.entries.filter { $0.source != .gmail }.compactMap(\.note) + news.map(\.text)
        var seen = Set<URL>()
        let recordings = texts.flatMap(Recordings.found).filter { seen.insert($0.url).inserted }

        let reviewFrom = cal.date(byAdding: .day, value: -max(headsUpDays, 1), to: cal.startOfDay(for: due))
        return PrepPack(group: g, coverage: Array(dedupe(texts.map(Rail.linkNames).flatMap(coverage)).prefix(6)), news: news,
                        recordings: Array(recordings.prefix(12)), reviewFrom: reviewFrom)
    }

    /// The one-page prep sheet (Markdown, readable in any text app).
    static func sheet(_ p: PrepPack, fmt: Fmt, savedFiles: [String] = []) -> String {
        let g = p.group
        var s = "# \(g.title)\n\n"
        s += "- **Course:** \(g.course ?? "—")\n"
        s += "- **When:** \(fmt.string(g.start, g.allDay ? "EEEE, MMMM d" : "EEEE, MMMM d 'at' h:mm a"))\n"
        if let r = p.reviewFrom { s += "- **Start reviewing:** \(fmt.string(r, "EEEE, MMMM d"))\n" }
        if let u = g.entries.compactMap({ safeLink($0.canvasURL) ?? safeLink($0.webURL) }).first { s += "- **Link:** \(u.absoluteString)\n" }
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
                if let u = safeLink(n.url) { s += "\n\(u.absoluteString)\n" }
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
        s += "\n---\nMade by Listy on this Mac\(p.news.isEmpty ? "" : ", with emails from your Gmail").\n"
        return s
    }
}

// MARK: - Saving a prep pack

/// Saves a prep sheet into the pack's folder on this Mac (or your iCloud Drive). Nothing goes anywhere else.
@MainActor
final class PrepSaver: ObservableObject {
    /// Why a sheet didn't save, by its pack.
    @Published private(set) var problems: [String: String] = [:]

    nonisolated static let sheetName = "Prep sheet.md"

    func folder(for p: PrepPack, fmt: Fmt) -> URL {
        let course = Storage.safeName(p.group.course ?? "Other")
        let title = Storage.safeName(p.group.title) + " (" + fmt.string(p.group.start, "MMM d") + ")"
        return Storage.prepFolder.appendingPathComponent(course, isDirectory: true).appendingPathComponent(title, isDirectory: true)
    }

    func save(_ p: PrepPack, fmt: Fmt) {
        let dir = folder(for: p, fmt: fmt)
        do {
            try Self.write(p, to: dir, fmt: fmt)
            problems[p.id] = nil
        } catch {
            problems[p.id] = error.localizedDescription
        }
    }

    nonisolated static func write(_ p: PrepPack, to dir: URL, fmt: Fmt) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // (Files you put there, and what earlier versions downloaded, are on the sheet too.)
        let others = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [])
            .map(\.lastPathComponent).filter { $0 != sheetName }.sorted()
        let sheet = PrepBuilder.sheet(p, fmt: fmt, savedFiles: others)
        let target = dir.appendingPathComponent(sheetName)
        guard (try? String(contentsOf: target, encoding: .utf8)) != sheet else { return }
        makeRoom(at: target)
        try sheet.write(to: target, atomically: true, encoding: .utf8)
    }

    /// The sheet that was there from last time goes to the Trash: you may have written on it.
    nonisolated static func makeRoom(at target: URL) {
        let fm = FileManager.default
        if fm.fileExists(atPath: target.path) { try? fm.trashItem(at: target, resultingItemURL: nil) }
    }
}

// MARK: - Getting packs ready on their own

/// When a quiz or exam enters its review window, its prep sheet is saved once, so it's waiting in the Prep folder. Runs after
/// each read. Turn it off in Settings.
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

    static func run(exams: [DeadlineGroup], saver: PrepSaver, store: ConfigStore, mail: [SourceEntry]) {
        guard store.config.autoPrep else { return }
        let fmt = Fmt(tz: store.timeZone)
        for g in due(exams, headsUpDays: store.config.examHeadsUpDays, cal: store.calendar) {
            let p = PrepBuilder.build(group: g, mail: mail, headsUpDays: store.config.examHeadsUpDays, cal: store.calendar)
            let sheet = saver.folder(for: p, fmt: fmt).appendingPathComponent(PrepSaver.sheetName)
            guard p.hasMaterials, !FileManager.default.fileExists(atPath: sheet.path) else { continue }
            saver.save(p, fmt: fmt)
        }
    }
}
