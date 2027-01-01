import Foundation
import AppKit

/// A lecture recording: Zoom, Microsoft Stream/Teams, YouTube, Google Drive, Panopto or Kaltura.
struct Recording: Identifiable, Hashable {
    let title: String
    let url: URL
    let kind: String

    var id: String { url.absoluteString }
    /// What it is and where it really goes. (Its name is whatever someone wrote in an invitation.)
    var source: String { [kind, url.host].compactMap { $0 }.joined(separator: " · ") }
}

/// Everything gathered for one quiz or exam: from its instructions.
struct PrepPack {
    let group: DeadlineGroup
    /// Lines that say what's covered.
    let coverage: [String]
    let recordings: [Recording]
    let reviewFrom: Date?

    var id: String { group.taskKey }
    var hasMaterials: Bool { !recordings.isEmpty || !coverage.isEmpty }
}

enum Recordings {
    /// The kind of recording a link is, or nil if it isn't one.
    static func kind(of url: URL) -> String? {
        let host = (url.host ?? "").lowercased()
        let path = url.path.lowercased()
        /// That site itself, or a part of it. ("notzoom.us" isn't zoom.us.)
        func at(_ site: String) -> Bool { host == site || host.hasSuffix("." + site) }
        if at("zoom.us") && (path.contains("/rec/") || path.contains("/recording")) { return "Zoom recording" }
        if at("microsoftstream.com") { return "Microsoft Stream" }
        if at("sharepoint.com") && (path.contains("/:v:/") || path.contains("stream.aspx") || path.hasSuffix(".mp4")) { return "Microsoft Stream" }
        if at("youtu.be") || at("youtube.com") { return "YouTube" }
        if at("vimeo.com") { return "Vimeo" }
        if at("loom.com") { return "Loom" }
        if at("panopto.com") || at("panopto.eu") { return "Panopto" }
        if at("kaltura.com") { return "Kaltura" }
        if host == "drive.google.com" && (path.contains("/file/") || path.contains("/open")) {
            return url.absoluteString.lowercased().contains("video") ? "Google Drive video" : nil
        }
        if [".mp4", ".mov", ".m4v", ".webm"].contains(where: { path.hasSuffix($0) }) { return "Video file" }
        return nil
    }

    static func soundsLikeRecording(_ title: String) -> Bool {
        let t = title.lowercased()
        return ["recording", "recorded", "lecture video", "video lecture", "playback"].contains { t.contains($0) }
    }

    /// The recordings a text links to. Some are written as "[Week 9 class] (https://…)"; others are just the address.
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
    /// Words that mark a sentence as saying what's covered.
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

    /// Drops lines that say the same thing twice ("Coverage: Chapters 5 and 6…" from two places),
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

    static func build(group g: DeadlineGroup, headsUpDays: Int, cal: Calendar) -> PrepPack {
        let due = g.start

        // What's covered, and recordings: from its instructions.
        let texts = g.entries.compactMap(\.note)
        var seen = Set<URL>()
        let recordings = texts.flatMap(Recordings.found).filter { seen.insert($0.url).inserted }

        let reviewFrom = cal.date(byAdding: .day, value: -max(headsUpDays, 1), to: cal.startOfDay(for: due))
        return PrepPack(group: g, coverage: Array(dedupe(texts.map(Rail.linkNames).flatMap(coverage)).prefix(6)),
                        recordings: Array(recordings.prefix(12)), reviewFrom: reviewFrom)
    }

    /// The one-page prep sheet (Markdown, readable in any text app).
    static func sheet(_ p: PrepPack, fmt: Fmt, savedFiles: [String] = []) -> String {
        let g = p.group
        var s = "# \(g.title)\n\n"
        s += "- **Course:** \(g.course ?? "—")\n"
        s += "- **When:** \(fmt.string(g.start, g.allDay ? "EEEE, MMMM d" : "EEEE, MMMM d 'at' h:mm a"))\n"
        if let r = p.reviewFrom { s += "- **Start reviewing:** \(fmt.string(r, "EEEE, MMMM d"))\n" }
        if !p.coverage.isEmpty {
            s += "\n## What's covered\n\n"
            for c in p.coverage { s += "- \(c)\n" }
        }
        if !p.recordings.isEmpty {
            s += "\n## Recordings\n\n"
            for r in p.recordings { s += "- [\(r.title)](\(r.url.absoluteString)) · \(r.kind)\n" }
        }
        if !savedFiles.isEmpty {
            s += "\n## Files in this folder\n\n"
            for f in savedFiles { s += "- \(f)\n" }
        }
        s += "\n---\nMade by Listy on this Mac.\n"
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

    /// The sheets being written now, by their packs.
    private var writing: Set<String> = []
    /// (One after the other.)
    private let side = DispatchQueue(label: "listy.prep-sheets", qos: .userInitiated)
    /// How a sheet is written. (The tests use another way.)
    var write: (PrepPack, URL, Fmt) throws -> Void = { try PrepSaver.write($0, to: $1, fmt: $2) }

    /// Written on the side: the first time, macOS asks whether Listy may use your Documents folder, and whoever writes there
    /// stands still until you answer.
    func save(_ p: PrepPack, fmt: Fmt) async {
        guard writing.insert(p.id).inserted else { return }
        let dir = folder(for: p, fmt: fmt), write = self.write
        let problem: String? = await withCheckedContinuation { go in
            side.async {
                do {
                    try write(p, dir, fmt)
                    go.resume(returning: nil)
                } catch { go.resume(returning: error.localizedDescription) }
            }
        }
        writing.remove(p.id)
        // (Also when there's nothing to say: the page looks for the sheet again.)
        problems[p.id] = problem
    }

    nonisolated static func write(_ p: PrepPack, to dir: URL, fmt: Fmt) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // (Files you put there are on the sheet too.)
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

    static func run(exams: [DeadlineGroup], saver: PrepSaver, store: ConfigStore) async {
        guard store.config.autoPrep else { return }
        let fmt = Fmt(tz: store.timeZone)
        for g in due(exams, headsUpDays: store.config.examHeadsUpDays, cal: store.calendar) {
            let p = PrepBuilder.build(group: g, headsUpDays: store.config.examHeadsUpDays, cal: store.calendar)
            let sheet = saver.folder(for: p, fmt: fmt).appendingPathComponent(PrepSaver.sheetName)
            guard p.hasMaterials, !FileManager.default.fileExists(atPath: sheet.path) else { continue }
            await saver.save(p, fmt: fmt)
        }
    }
}
