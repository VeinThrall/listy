import XCTest
@testable import Listy

/// Checks of the newer features: work with no due date, AnimoSpace reading, Exam Prep, sticky notes and storage.
/// Nothing here touches the network, your Keychain or your saved data. Run with `swift test`.
final class FeatureTests: XCTestCase {
    let tz = TimeZone(identifier: "Asia/Manila")!
    var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tz
        return c
    }

    func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func flexID(_ n: Int) -> CanvasClient.FlexID {
        try! JSONDecoder().decode(CanvasClient.FlexID.self, from: Data("\(n)".utf8))
    }

    func assignment(name: String = "Reading log", due: String? = nil, lock: String? = nil, published: Bool = true,
                    types: [String] = ["online_text_entry"], submission: CanvasReader.Submission? = nil,
                    description: String? = nil) -> CanvasReader.Assignment {
        CanvasReader.Assignment(id: flexID(12), name: name, due_at: due, lock_at: lock,
                                html_url: "https://dlsu.instructure.com/courses/1/assignments/12", description: description,
                                published: published, is_quiz_assignment: false, submission_types: types, submission: submission)
    }

    // MARK: No due date

    func testQuickAddNoDueDate() {
        XCTAssertEqual(QuickAdd.splitUndated("Read chapter 4, no due date").text, "Read chapter 4")
        XCTAssertTrue(QuickAdd.splitUndated("Read chapter 4, no due date").undated)
        XCTAssertTrue(QuickAdd.splitUndated("Practice set NO DEADLINE").undated)
        XCTAssertEqual(QuickAdd.splitUndated("Journal anytime").text, "Journal")
        XCTAssertFalse(QuickAdd.splitUndated("Essay fri 3pm").undated)
        XCTAssertEqual(QuickAdd.splitUndated("Essay fri 3pm").text, "Essay fri 3pm")
    }

    func testManualTaskWithNoDueDate() {
        var t = ManualTask(due: at(2026, 12, 18, 23, 59))
        t.title = "Read chapter 4"
        t.noDueDate = true
        XCTAssertTrue(t.isUndated)
        let e = t.entries(stations: StationDef.defaults, until: at(2027, 1, 31), cal: cal)
        XCTAssertEqual(e.count, 1)
        XCTAssertTrue(e[0].undated)
    }

    func testOpenUndatedAssignmentIsKept() {
        let a = assignment(description: "<p>Read <b>chapter 7</b></p>")
        let e = CanvasReader.undatedEntry(a, course: "FDNECON", courseName: "Economics", now: Date())
        XCTAssertEqual(e?.undated, true)
        XCTAssertEqual(e?.course, "FDNECON")
        XCTAssertEqual(e?.note, "Read chapter 7")
    }

    func testUndatedAssignmentsThatShouldNotShow() {
        let now = Date()
        XCTAssertNil(CanvasReader.undatedEntry(assignment(due: "2026-12-20T15:59:00Z"), course: "X", courseName: "X", now: now), "dated work goes to the calendar instead")
        XCTAssertNil(CanvasReader.undatedEntry(assignment(published: false), course: "X", courseName: "X", now: now), "unpublished")
        XCTAssertNil(CanvasReader.undatedEntry(assignment(types: ["not_graded"]), course: "X", courseName: "X", now: now), "not graded")
        XCTAssertNil(CanvasReader.undatedEntry(assignment(lock: "2020-01-01T00:00:00Z"), course: "X", courseName: "X", now: now), "closed")
        let sub = CanvasReader.Submission(workflow_state: "submitted", submitted_at: "2026-12-01T00:00:00Z")
        XCTAssertNil(CanvasReader.undatedEntry(assignment(submission: sub), course: "X", courseName: "X", now: now), "turned in")
    }

    func testUndatedDuplicatesAreGrouped() {
        var a = SourceEntry(id: "a", source: .canvas, title: "Reading log", start: Date())
        a.undated = true
        a.canvasURL = URL(string: "https://dlsu.instructure.com/courses/1/assignments/9")
        var b = SourceEntry(id: "b", source: .gmail, title: "Reading log", start: Date())
        b.undated = true
        b.canvasURL = a.canvasURL
        let groups = SyncEngine.anytimeGroups([a, b])
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups.first?.entries.count, 2, "both sources are kept inside the group")
    }

    // MARK: AnimoSpace reading

    func testUnguard() {
        XCTAssertEqual(String(decoding: CanvasClient.unguard(Data("while(1);{\"a\":1}".utf8)), as: UTF8.self), "{\"a\":1}")
        XCTAssertEqual(String(decoding: CanvasClient.unguard(Data("{\"a\":1}".utf8)), as: UTF8.self), "{\"a\":1}")
    }

    func testHTMLToPlainText() {
        XCTAssertEqual(HTMLText.plain("<p>Hi&nbsp;&amp; welcome</p><script>x()</script>"), "Hi & welcome")
        XCTAssertEqual(HTMLText.plain("<ul><li>One</li><li>Two</li></ul>"), "• One\n• Two")
        XCTAssertEqual(HTMLText.plain(""), "")
    }

    func testLinksInHTML() {
        let links = HTMLText.links("<a href=\"https://dlsu.zoom.us/rec/share/x\">Rec</a> <a href='https://a.org/?p=1&amp;q=2'>A</a>")
        XCTAssertEqual(links.map(\.url), ["https://dlsu.zoom.us/rec/share/x", "https://a.org/?p=1&q=2"])
        XCTAssertEqual(links.first?.text, "Rec")
    }

    func testRecordingKinds() {
        XCTAssertEqual(Recordings.kind(of: URL(string: "https://dlsu.zoom.us/rec/play/abc")!), "Zoom recording")
        XCTAssertEqual(Recordings.kind(of: URL(string: "https://www.youtube.com/watch?v=abc")!), "YouTube")
        XCTAssertEqual(Recordings.kind(of: URL(string: "https://vimeo.com/123")!), "Vimeo")
        XCTAssertEqual(Recordings.kind(of: URL(string: "https://www.loom.com/share/abc")!), "Loom")
        XCTAssertNotNil(Recordings.kind(of: URL(string: "https://dlsu.instructure.com/files/lecture.mp4")!))
        XCTAssertNil(Recordings.kind(of: URL(string: "https://dlsu.instructure.com/courses/1/pages/syllabus")!))
    }

    func testCanvasFileLinks() {
        let base = URL(string: "https://dlsu.instructure.com")!
        XCTAssertEqual(CanvasFiles.apiURL(for: URL(string: "https://dlsu.instructure.com/courses/12/files/345?wrap=1")!, base: base)?.absoluteString,
                       "https://dlsu.instructure.com/api/v1/courses/12/files/345")
        XCTAssertNil(CanvasFiles.apiURL(for: URL(string: "https://other.example/courses/12/files/345")!, base: base), "only your school's own site")
    }

    // MARK: Exam Prep

    func testKeywords() {
        let k = PrepBuilder.keywords("Quiz 4: Ratio Analysis")
        XCTAssertTrue(k.contains("quiz 4"))
        XCTAssertTrue(k.contains("ratio"))
        XCTAssertFalse(k.contains("the"))
    }

    func testCoverage() {
        XCTAssertEqual(PrepBuilder.coverage(in: "Quiz 4 opens Friday. It covers Chapters 5 and 6. Good luck!"), ["It covers Chapters 5 and 6."])
        XCTAssertTrue(PrepBuilder.coverage(in: "The recording of the Chapter 5 class is up.").isEmpty)
        XCTAssertEqual(PrepBuilder.dedupe(["Coverage: Chapters 5 and 6.", "Coverage: Chapters 5 and 6 and the Week 9 set."]),
                       ["Coverage: Chapters 5 and 6 and the Week 9 set."])
    }

    func testQuizDetails() {
        let q = QuizInfo(id: "1", course: nil, title: "Q", due: nil, timeLimit: 30, questions: 1, attempts: -1, points: 12.5, details: "", url: nil)
        XCTAssertEqual(PrepBuilder.details(q), ["Time limit: 30 minutes", "1 question", "Unlimited attempts", "12.5 points"])
        XCTAssertEqual(PrepBuilder.details(nil), [])
    }

    func testPrepPackFromSampleClasses() {
        let now = Date()
        var quiz = SourceEntry(id: "q", source: .canvas, title: "Quiz 4: Ratio Analysis", start: now.addingTimeInterval(2 * 86_400))
        quiz.course = "FDNACCT"
        quiz.kind = "Quiz"
        quiz.canvasURL = URL(string: "https://dlsu.instructure.com/courses/1/quizzes/44")
        let p = PrepBuilder.build(group: DeadlineGroup(entries: [quiz]), library: Demo.library(now: now).first, mail: [],
                                  headsUpDays: 3, cal: cal, now: now)
        XCTAssertEqual(p.quiz?.id, "44")
        XCTAssertFalse(p.news.isEmpty)
        XCTAssertFalse(p.files.isEmpty)
        XCTAssertFalse(p.recordings.isEmpty)
        XCTAssertTrue(p.coverage.contains { $0.contains("Chapters 5 and 6") })
        let sheet = PrepBuilder.sheet(p, fmt: Fmt(tz: tz), savedFiles: [])
        XCTAssertTrue(sheet.hasPrefix("# Quiz 4: Ratio Analysis"))
    }

    @MainActor
    func testPacksGetReadyInsideTheReviewWindow() {
        let now = at(2026, 12, 15, 9)
        let soon = DeadlineGroup(entries: [SourceEntry(id: "s", source: .canvas, title: "Quiz 4", start: at(2026, 12, 17, 15))])
        let later = DeadlineGroup(entries: [SourceEntry(id: "l", source: .canvas, title: "Final Exam", start: at(2027, 1, 4, 8))])
        let past = DeadlineGroup(entries: [SourceEntry(id: "p", source: .canvas, title: "Quiz 3", start: at(2026, 12, 14, 8))])
        XCTAssertEqual(AutoPrep.due([soon, later, past], headsUpDays: 3, cal: cal, now: now).map(\.id), ["s"])
        XCTAssertEqual(AutoPrep.due([later], headsUpDays: 30, cal: cal, now: now).map(\.id), ["l"], "a longer heads-up starts sooner")
        XCTAssertEqual(AutoPrep.due([soon], headsUpDays: 0, cal: cal, now: now).map(\.id), ["s"], "never less than three days")
        XCTAssertTrue(Config().autoPrep)
    }

    // MARK: Sticky notes

    func testOldNotesStillLoad() throws {
        let json = Data("{\"id\":\"n1\",\"content\":\"week\",\"style\":{\"paper\":16777215,\"font\":\"mono\"}}".utf8)
        let n = try JSONDecoder().decode(StickyNote.self, from: json)
        XCTAssertEqual(n.content, .week)
        XCTAssertEqual(n.style.font, .mono)
        XCTAssertEqual(n.style.paper, 0xFFFFFF)
    }

    func testNotesRoundTrip() throws {
        let start = StickyNote.starters
        let back = try JSONDecoder().decode([StickyNote].self, from: JSONEncoder().encode(start))
        XCTAssertEqual(back, start)
        XCTAssertEqual(start.filter(\.onDesktop).count, 1, "one note on the desktop to start with")
    }

    // MARK: Updating from Animo Deadlines

    func testOldDataFolderMovesToListy() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("listy-test-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        let old = root.appendingPathComponent("AnimoDeadlines"), new = root.appendingPathComponent("Listy")
        try fm.createDirectory(at: old, withIntermediateDirectories: true)
        try Data("[1]".utf8).write(to: old.appendingPathComponent("notes.json"))
        XCTAssertEqual(LegacyMigration.moveFolder(from: old, to: new), 1)
        XCTAssertTrue(fm.fileExists(atPath: new.appendingPathComponent("notes.json").path))
        XCTAssertFalse(fm.fileExists(atPath: old.path))
    }

    func testListysOwnFilesAreNeverReplaced() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("listy-test-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        let old = root.appendingPathComponent("AnimoDeadlines"), new = root.appendingPathComponent("Listy")
        try fm.createDirectory(at: old, withIntermediateDirectories: true)
        try fm.createDirectory(at: new, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: old.appendingPathComponent("notes.json"))
        try Data("old".utf8).write(to: old.appendingPathComponent("completed.json"))
        try Data("mine".utf8).write(to: new.appendingPathComponent("notes.json"))
        XCTAssertEqual(LegacyMigration.moveFolder(from: old, to: new), 1)
        XCTAssertEqual(try Data(contentsOf: new.appendingPathComponent("notes.json")), Data("mine".utf8))
        XCTAssertTrue(fm.fileExists(atPath: new.appendingPathComponent("completed.json").path))
    }

    func testOldSettingsFillInButNeverOverride() {
        let m = LegacyMigration.merged(old: ["config": "old", "page": "orders"], into: ["config": "new"])
        XCTAssertEqual(m["config"] as? String, "new")
        XCTAssertEqual(m["page"] as? String, "orders")
        XCTAssertEqual(LegacyMigration.oldBundleID, "local.animodeadlines.app")
    }

    func testEverySignInIsMoved() {
        XCTAssertEqual(Set(SecretKey.allCases.map(\.rawValue)),
                       ["canvasToken", "canvasFeedURL", "googleClientSecret", "googleRefreshToken", "googleICSURL", "canvasSession", "accessCode"])
        XCTAssertEqual(Keychain.service, "Listy")
    }

    // MARK: Colors, sounds and note options

    func testSchoolThemes() {
        XCTAssertEqual(Config().school, .dlsu)
        XCTAssertEqual(SchoolTheme.dlsu.accentHex.0, 0x00703C, "La Salle green")
        XCTAssertEqual(SchoolTheme.up.accentHex.0, 0x7B1113, "UP maroon")
        XCTAssertEqual(SchoolTheme.up.secondHex.0, 0x014421, "UP forest green")
        XCTAssertEqual(SchoolTheme.allCases.count, 2)
        for t in SchoolTheme.allCases {
            XCTAssertFalse(StationColor.isDark(t.inkHex.1) && t.inkHex.1 == t.accentHex.0, "dark-mode text is lifted for \(t)")
            XCTAssertTrue(StationColor.isDark(t.accentHex.0), "white text reads on the \(t) fill")
        }
    }

    func testSchoolAndVolumeAreSavedSafely() throws {
        let c = try JSONDecoder().decode(Config.self, from: Data("{\"school\":\"up\",\"soundVolume\":-3}".utf8))
        XCTAssertEqual(c.school, .up)
        XCTAssertEqual(c.soundVolume, 0)
        let odd = try JSONDecoder().decode(Config.self, from: Data("{\"school\":\"somewhere\"}".utf8))
        XCTAssertEqual(odd.school, .dlsu)
    }

    func testSoundSet() {
        // 20, plus the receipt printer's line, totals and tear.
        XCTAssertEqual(SoundEffect.allCases.count, 23)
        XCTAssertEqual(Set(SoundEffect.allCases.map(\.rawValue)).count, 23)
        XCTAssertEqual(Set(SoundEffect.allCases.map(\.label)).count, 23)
    }

    func testSoundFilesExistInTheProject() {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for e in SoundEffect.allCases {
            let f = root.appendingPathComponent("Support/Sounds/\(e.rawValue).caf")
            XCTAssertTrue(FileManager.default.fileExists(atPath: f.path), "missing \(f.lastPathComponent)")
        }
    }

    func testNoteOptionsLoadFromOlderNotes() throws {
        let s = try JSONDecoder().decode(NoteStyle.self, from: Data("{\"paper\":16773560,\"font\":\"serif\"}".utf8))
        XCTAssertEqual(s.font, .serif)
        XCTAssertEqual(s.finish, .paper)
        XCTAssertEqual(s.maxItems, 6)
        XCTAssertTrue(s.details)
        XCTAssertEqual(s.align, .leading)
        XCTAssertEqual(s.spacing, .regular)
        XCTAssertEqual(s.bullet, .dot)
        XCTAssertNil(s.inkColor)
        XCTAssertNil(s.paper2)
        XCTAssertFalse(s.border)
        XCTAssertEqual(s.sticker, "")
    }

    func testNoteOptionsRoundTrip() throws {
        var s = NoteStyle(paper: 0x1F3A2E, font: .marker)
        s.finish = .glass; s.maxItems = 3; s.details = false; s.align = .center; s.spacing = .airy
        s.bullet = .blank; s.inkColor = 0xFFFFFF; s.paper2 = 0x00703C; s.border = true; s.sticker = "🌿"
        let back = try JSONDecoder().decode(NoteStyle.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
        XCTAssertEqual(back.gradientEnd, 0x00703C)
    }

    func testNoteLimits() throws {
        let s = try JSONDecoder().decode(NoteStyle.self, from: Data("{\"maxItems\":0,\"sticker\":\"abcdefgh\"}".utf8))
        XCTAssertEqual(s.maxItems, 1)
        XCTAssertEqual(s.sticker, "abcd")
        XCTAssertEqual(NoteStyle.papers.count, 12)
        XCTAssertTrue(NoteStyle.papers.contains(0x00703C) && NoteStyle.papers.contains(0x7B1113), "school colors are offered")
    }

    // MARK: Storage and privacy

    func testSafeFileNames() {
        XCTAssertEqual(Storage.safeName("Quiz 4: Ratios/Trends"), "Quiz 4 Ratios Trends")
        XCTAssertEqual(Storage.safeName("..hidden"), "hidden")
        XCTAssertEqual(Storage.safeName("  ", fallback: "file"), "file")
    }

    func testDataStaysOnThisMacByDefault() {
        let c = Config()
        XCTAssertEqual(c.dataLocation, .thisMac)
        XCTAssertTrue(Storage.folder(for: .thisMac).path.contains("Library/Application Support/Listy"))
        XCTAssertEqual(c.canvasMode, .signIn, "sign in, no links or tokens to paste")
    }

    func testICloudIsYourOwnDrive() {
        if let drive = Storage.iCloudDrive {
            XCTAssertTrue(drive.path.contains("Library/Mobile Documents/com~apple~CloudDocs"))
            XCTAssertTrue(Storage.folder(for: .iCloud).path.hasPrefix(drive.path))
        } else {
            XCTAssertEqual(Storage.folder(for: .iCloud), Storage.folder(for: .thisMac))
        }
    }
}
