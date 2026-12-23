import AppKit
import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Checks of the newer features: work with no due date, AnimoSpace reading, Exam Prep, sticky notes and storage.
    /// Nothing here touches the network, your Keychain or your saved data. Run with `swift test`.
    @MainActor
    struct FeatureTests {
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

        @Test func testQuickAddNoDueDate() {
            #expect(QuickAdd.splitUndated("Read chapter 4, no due date").text == "Read chapter 4")
            #expect(QuickAdd.splitUndated("Read chapter 4, no due date").undated)
            #expect(QuickAdd.splitUndated("Practice set NO DEADLINE").undated)
            #expect(QuickAdd.splitUndated("Journal anytime").text == "Journal")
            #expect(!QuickAdd.splitUndated("Essay fri 3pm").undated)
            #expect(QuickAdd.splitUndated("Essay fri 3pm").text == "Essay fri 3pm")
        }

        @Test func testManualTaskWithNoDueDate() {
            var t = ManualTask(due: at(2026, 12, 18, 23, 59))
            t.title = "Read chapter 4"
            t.noDueDate = true
            #expect(t.isUndated)
            let e = t.entries(stations: StationDef.defaults, until: at(2027, 1, 31), cal: cal)
            #expect(e.count == 1)
            #expect(e[0].undated)
        }

        @Test func testOpenUndatedAssignmentIsKept() {
            let a = assignment(description: "<p>Read <b>chapter 7</b></p>")
            let e = CanvasReader.undatedEntry(a, course: "FDNECON", courseName: "Economics", now: Date())
            #expect(e?.undated == true)
            #expect(e?.course == "FDNECON")
            #expect(e?.note == "Read chapter 7")
        }

        @Test func testUndatedAssignmentsThatShouldNotShow() {
            let now = Date()
            #expect(CanvasReader.undatedEntry(assignment(due: "2026-12-20T15:59:00Z"), course: "X", courseName: "X", now: now) == nil, "dated work goes to the calendar instead")
            #expect(CanvasReader.undatedEntry(assignment(published: false), course: "X", courseName: "X", now: now) == nil, "unpublished")
            #expect(CanvasReader.undatedEntry(assignment(types: ["not_graded"]), course: "X", courseName: "X", now: now) == nil, "not graded")
            #expect(CanvasReader.undatedEntry(assignment(lock: "2020-01-01T00:00:00Z"), course: "X", courseName: "X", now: now) == nil, "closed")
            let sub = CanvasReader.Submission(workflow_state: "submitted", submitted_at: "2026-12-01T00:00:00Z")
            #expect(CanvasReader.undatedEntry(assignment(submission: sub), course: "X", courseName: "X", now: now) == nil, "turned in")
        }

        @Test func testUndatedDuplicatesAreGrouped() {
            var a = SourceEntry(id: "a", source: .canvas, title: "Reading log", start: Date())
            a.undated = true
            a.canvasURL = URL(string: "https://dlsu.instructure.com/courses/1/assignments/9")
            var b = SourceEntry(id: "b", source: .gmail, title: "Reading log", start: Date())
            b.undated = true
            b.canvasURL = a.canvasURL
            let groups = SyncEngine.anytimeGroups([a, b])
            #expect(groups.count == 1)
            #expect(groups.first?.entries.count == 2, "both sources are kept inside the group")
        }

        // MARK: AnimoSpace reading

        @Test func testUnguard() {
            #expect(String(decoding: CanvasClient.unguard(Data("while(1);{\"a\":1}".utf8)), as: UTF8.self) == "{\"a\":1}")
            #expect(String(decoding: CanvasClient.unguard(Data("{\"a\":1}".utf8)), as: UTF8.self) == "{\"a\":1}")
        }

        @Test func testHTMLToPlainText() {
            #expect(HTMLText.plain("<p>Hi&nbsp;&amp; welcome</p><script>x()</script>") == "Hi & welcome")
            #expect(HTMLText.plain("<ul><li>One</li><li>Two</li></ul>") == "• One\n• Two")
            #expect(HTMLText.plain("") == "")
        }

        @Test func testLinksInHTML() {
            let links = HTMLText.links("<a href=\"https://dlsu.zoom.us/rec/share/x\">Rec</a> <a href='https://a.org/?p=1&amp;q=2'>A</a>")
            #expect(links.map(\.url) == ["https://dlsu.zoom.us/rec/share/x", "https://a.org/?p=1&q=2"])
            #expect(links.first?.text == "Rec")
        }

        @Test func testRecordingKinds() {
            #expect(Recordings.kind(of: URL(string: "https://dlsu.zoom.us/rec/play/abc")!) == "Zoom recording")
            #expect(Recordings.kind(of: URL(string: "https://www.youtube.com/watch?v=abc")!) == "YouTube")
            #expect(Recordings.kind(of: URL(string: "https://vimeo.com/123")!) == "Vimeo")
            #expect(Recordings.kind(of: URL(string: "https://www.loom.com/share/abc")!) == "Loom")
            #expect(Recordings.kind(of: URL(string: "https://dlsu.instructure.com/files/lecture.mp4")!) != nil)
            #expect(Recordings.kind(of: URL(string: "https://dlsu.instructure.com/courses/1/pages/syllabus")!) == nil)
        }

        @Test func testCanvasFileLinks() {
            let base = URL(string: "https://dlsu.instructure.com")!
            #expect(CanvasFiles.apiURL(for: URL(string: "https://dlsu.instructure.com/courses/12/files/345?wrap=1")!, base: base)?.absoluteString == "https://dlsu.instructure.com/api/v1/courses/12/files/345")
            #expect(CanvasFiles.apiURL(for: URL(string: "https://other.example/courses/12/files/345")!, base: base) == nil, "only your school's own site")
        }

        // MARK: Exam Prep

        @Test func testKeywords() {
            let k = PrepBuilder.keywords("Quiz 4: Ratio Analysis")
            #expect(k.contains("quiz 4"))
            #expect(k.contains("ratio"))
            #expect(!k.contains("the"))
        }

        @Test func testCoverage() {
            #expect(PrepBuilder.coverage(in: "Quiz 4 opens Friday. It covers Chapters 5 and 6. Good luck!") == ["It covers Chapters 5 and 6."])
            #expect(PrepBuilder.coverage(in: "The recording of the Chapter 5 class is up.").isEmpty)
            #expect(PrepBuilder.dedupe(["Coverage: Chapters 5 and 6.", "Coverage: Chapters 5 and 6 and the Week 9 set."]) == ["Coverage: Chapters 5 and 6 and the Week 9 set."])
        }

        @Test func testQuizDetails() {
            let q = QuizInfo(id: "1", course: nil, title: "Q", due: nil, timeLimit: 30, questions: 1, attempts: -1, points: 12.5, details: "", url: nil)
            #expect(PrepBuilder.details(q) == ["Time limit: 30 minutes", "1 question", "Unlimited attempts", "12.5 points"])
            #expect(PrepBuilder.details(nil) == [])
        }

        /// Two course files with one name are both kept, and neither takes the place of Listy's own sheet.
        @Test func testStudyFilesWithOneName() {
            #expect(PrepDownloader.freeName("Notes.pdf", beside: []) == "Notes.pdf")
            #expect(PrepDownloader.freeName("notes.pdf", beside: ["Notes.pdf"]) == "notes 2.pdf")
            #expect(PrepDownloader.freeName("Notes.pdf", beside: ["Notes.pdf", "Notes 2.pdf"]) == "Notes 3.pdf")
            #expect(PrepDownloader.freeName("Prep sheet.md", beside: []) == "Prep sheet 2.md")
            #expect(PrepDownloader.freeName("Syllabus", beside: ["Syllabus"]) == "Syllabus 2")
        }

        /// The time limit on your card is this quiz's, never another's.
        @Test func testQuizDetailsAreFromTheSameQuiz() {
            func quiz(_ id: String, _ title: String) -> QuizInfo {
                QuizInfo(id: id, course: "FDNACCT", title: title, due: nil, timeLimit: 45, questions: 30, attempts: 1, points: 20, details: "", url: nil)
            }
            func ticket(_ title: String) -> DeadlineGroup {
                DeadlineGroup(entries: [SourceEntry(id: "manual:1", source: .manual, title: title, start: Date())])
            }
            let four = quiz("4", "Quiz 4: Ratio Analysis"), three = quiz("3", "Quiz 3: Ratio Analysis")
            #expect(PrepBuilder.matchQuiz(ticket("Quiz 3"), in: [four]) == nil)
            #expect(PrepBuilder.matchQuiz(ticket("Quiz 3: Ratio Analysis"), in: [four]) == nil, "only the number tells them apart")
            #expect(PrepBuilder.matchQuiz(ticket("Quiz 3"), in: [four, three])?.id == "3")
            #expect(PrepBuilder.matchQuiz(ticket("Ratio analysis quiz 4"), in: [three, four])?.id == "4")
        }

        @Test func testPrepPackFromSampleClasses() {
            let now = Date()
            var quiz = SourceEntry(id: "q", source: .canvas, title: "Quiz 4: Ratio Analysis", start: now.addingTimeInterval(2 * 86_400))
            quiz.course = "FDNACCT"
            quiz.kind = "Quiz"
            quiz.canvasURL = URL(string: "https://dlsu.instructure.com/courses/1/quizzes/44")
            let p = PrepBuilder.build(group: DeadlineGroup(entries: [quiz]), library: Demo.library(now: now).first, mail: [],
                                      headsUpDays: 3, cal: cal, now: now)
            #expect(p.quiz?.id == "44")
            #expect(!p.news.isEmpty)
            #expect(!p.files.isEmpty)
            #expect(!p.recordings.isEmpty)
            #expect(p.coverage.contains { $0.contains("Chapters 5 and 6") })
            let sheet = PrepBuilder.sheet(p, fmt: Fmt(tz: tz), savedFiles: [])
            #expect(sheet.hasPrefix("# Quiz 4: Ratio Analysis"))
        }

        @MainActor
        @Test func testPacksGetReadyInsideTheReviewWindow() {
            let now = at(2026, 12, 15, 9)
            let soon = DeadlineGroup(entries: [SourceEntry(id: "s", source: .canvas, title: "Quiz 4", start: at(2026, 12, 17, 15))])
            let later = DeadlineGroup(entries: [SourceEntry(id: "l", source: .canvas, title: "Final Exam", start: at(2027, 1, 4, 8))])
            let past = DeadlineGroup(entries: [SourceEntry(id: "p", source: .canvas, title: "Quiz 3", start: at(2026, 12, 14, 8))])
            #expect(AutoPrep.due([soon, later, past], headsUpDays: 3, cal: cal, now: now).map(\.id) == ["s"])
            #expect(AutoPrep.due([later], headsUpDays: 30, cal: cal, now: now).map(\.id) == ["l"], "a longer heads-up starts sooner")
            #expect(AutoPrep.due([soon], headsUpDays: 0, cal: cal, now: now).map(\.id) == ["s"], "never less than three days")
            #expect(Config().autoPrep)
        }

        // MARK: Sticky notes

        @Test func testOldNotesStillLoad() throws {
            let json = Data("{\"id\":\"n1\",\"content\":\"week\",\"style\":{\"paper\":16777215,\"font\":\"mono\"}}".utf8)
            let n = try JSONDecoder().decode(StickyNote.self, from: json)
            #expect(n.content == .week)
            #expect(n.style.font == .mono)
            #expect(n.style.paper == 0xFFFFFF)
        }

        @Test func testNotesRoundTrip() throws {
            let start = StickyNote.starters
            let taped = start.filter { $0.style.tape }.count
            #expect(taped == start.count, "every note you start with is taped up")
            let back = try JSONDecoder().decode([StickyNote].self, from: JSONEncoder().encode(start))
            #expect(back == start)
            #expect(start.filter(\.onDesktop).count == 1, "one note on the desktop to start with")
        }

        @Test func testTheStarterWithoutTapeGetsIt() {
            var saved = StickyNote.starters
            saved[2].style.tape = false
            let fixed = StickyNote.taped(saved)
            let styles = fixed.map { $0.style }, wanted = StickyNote.starters.map { $0.style }
            #expect(styles == wanted)
            let ids = fixed.map { $0.id }, before = saved.map { $0.id }
            #expect(ids == before)
            // One you've restyled, or taken the tape off yourself, stays the way you made it.
            saved[2].style.paper = 0xFFFFFF
            saved[0].style.tape = false
            let kept = StickyNote.taped(saved)
            #expect(kept == saved)
        }

        // MARK: Updating from Animo Deadlines

        @Test func testOldDataFolderMovesToListy() throws {
            let fm = FileManager.default
            let root = fm.temporaryDirectory.appendingPathComponent("listy-test-\(UUID().uuidString)")
            defer { try? fm.removeItem(at: root) }
            let old = root.appendingPathComponent("AnimoDeadlines"), new = root.appendingPathComponent("Listy")
            try fm.createDirectory(at: old, withIntermediateDirectories: true)
            try Data("[1]".utf8).write(to: old.appendingPathComponent("notes.json"))
            #expect(LegacyMigration.moveFolder(from: old, to: new) == 1)
            #expect(fm.fileExists(atPath: new.appendingPathComponent("notes.json").path))
            #expect(!fm.fileExists(atPath: old.path))
        }

        @Test func testListysOwnFilesAreNeverReplaced() throws {
            let fm = FileManager.default
            let root = fm.temporaryDirectory.appendingPathComponent("listy-test-\(UUID().uuidString)")
            defer { try? fm.removeItem(at: root) }
            let old = root.appendingPathComponent("AnimoDeadlines"), new = root.appendingPathComponent("Listy")
            try fm.createDirectory(at: old, withIntermediateDirectories: true)
            try fm.createDirectory(at: new, withIntermediateDirectories: true)
            try Data("old".utf8).write(to: old.appendingPathComponent("notes.json"))
            try Data("old".utf8).write(to: old.appendingPathComponent("completed.json"))
            try Data("mine".utf8).write(to: new.appendingPathComponent("notes.json"))
            #expect(LegacyMigration.moveFolder(from: old, to: new) == 1)
            #expect(try Data(contentsOf: new.appendingPathComponent("notes.json")) == Data("mine".utf8))
            #expect(fm.fileExists(atPath: new.appendingPathComponent("completed.json").path))
        }

        @Test func testOldSettingsFillInButNeverOverride() {
            let m = LegacyMigration.merged(old: ["config": "old", "page": "orders"], into: ["config": "new"])
            #expect(m["config"] as? String == "new")
            #expect(m["page"] as? String == "orders")
            #expect(LegacyMigration.oldBundleID == "local.animodeadlines.app")
        }

        @Test func testEverySignInIsMoved() {
            #expect(Set(SecretKey.allCases.map(\.rawValue)) == ["canvasToken", "canvasFeedURL", "googleClientSecret", "googleRefreshToken", "googleICSURL", "canvasSession", "accessCode"])
            #expect(Keychain.service == "Listy")
        }

        // MARK: Colors, sounds and note options

        @Test func testSchoolThemes() {
            #expect(Config().school == .dlsu)
            #expect(SchoolTheme.dlsu.accentHex.0 == 0x00703C, "La Salle green")
            #expect(SchoolTheme.up.accentHex.0 == 0x7B1113, "UP maroon")
            #expect(SchoolTheme.up.secondHex.0 == 0x014421, "UP forest green")
            #expect(SchoolTheme.allCases.count == 2)
            for t in SchoolTheme.allCases {
                #expect(!(StationColor.isDark(t.inkHex.1) && t.inkHex.1 == t.accentHex.0), "dark-mode text is lifted for \(t)")
                #expect(StationColor.isDark(t.accentHex.0), "white text reads on the \(t) fill")
            }
        }

        @Test func testSchoolAndVolumeAreSavedSafely() throws {
            let c = try JSONDecoder().decode(Config.self, from: Data("{\"school\":\"up\",\"soundVolume\":-3}".utf8))
            #expect(c.school == .up)
            #expect(c.soundVolume == 0)
            let odd = try JSONDecoder().decode(Config.self, from: Data("{\"school\":\"somewhere\"}".utf8))
            #expect(odd.school == .dlsu)
        }

        @Test func testSoundSet() {
            #expect(SoundEffect.allCases.count == 24)
            #expect(Set(SoundEffect.allCases.map(\.rawValue)).count == 24)
        }

        @Test func testTheSameRecordingNeverPlaysTwiceInARow() {
            #expect(Sounds.another(than: nil, of: 1) == 0)
            #expect(Sounds.another(than: 0, of: 1) == 0)
            for count in 2...4 {
                var heard = Set<Int>(), last: Int?
                for _ in 0..<200 {
                    let take = Sounds.another(than: last, of: count)
                    #expect((0..<count).contains(take))
                    #expect(take != last)
                    heard.insert(take)
                    last = take
                }
                #expect(heard.count == count)
            }
            // A take that's no longer there (fewer recordings than last time) doesn't matter.
            #expect((0..<2).contains(Sounds.another(than: 7, of: 2)))
        }

        @Test func testSoundFilesExistInTheProject() {
            let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            let folder = root.appendingPathComponent("Support/Sounds")
            for e in SoundEffect.allCases {
                let f = folder.appendingPathComponent("\(e.rawValue).caf")
                #expect(FileManager.default.fileExists(atPath: f.path), "missing \(f.lastPathComponent)")
            }
            // Nothing is left over: every file belongs to a sound, and extra takes are numbered 2, 3… with no gaps.
            let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.filter { $0.hasSuffix(".caf") } ?? []
            let names = Set(files.map { String($0.dropLast(4)) })
            for n in names {
                let parts = n.split(separator: "-")
                #expect(SoundEffect(rawValue: String(parts[0])) != nil, "\(n) isn't a sound")
                if parts.count == 2, let take = Int(parts[1]) {
                    #expect(take == 2 || names.contains("\(parts[0])-\(take - 1)"), "\(n) leaves a gap")
                }
            }
        }

        @Test func testNoteOptionsLoadFromOlderNotes() throws {
            let s = try JSONDecoder().decode(NoteStyle.self, from: Data("{\"paper\":16773560,\"font\":\"serif\"}".utf8))
            #expect(s.font == .serif)
            #expect(s.finish == .paper)
            #expect(s.maxItems == 6)
            #expect(s.details)
            #expect(s.align == .leading)
            #expect(s.spacing == .regular)
            #expect(s.bullet == .dot)
            #expect(s.inkColor == nil)
            #expect(s.paper2 == nil)
            #expect(!s.border)
            #expect(s.sticker == "")
        }

        @Test func testNoteOptionsRoundTrip() throws {
            var s = NoteStyle(paper: 0x1F3A2E, font: .marker)
            s.finish = .glass; s.maxItems = 3; s.details = false; s.align = .center; s.spacing = .airy
            s.bullet = .blank; s.inkColor = 0xFFFFFF; s.paper2 = 0x00703C; s.border = true; s.sticker = "🌿"
            let back = try JSONDecoder().decode(NoteStyle.self, from: JSONEncoder().encode(s))
            #expect(back == s)
            #expect(back.gradientEnd == 0x00703C)
        }

        @Test func testNoteLimits() throws {
            let s = try JSONDecoder().decode(NoteStyle.self, from: Data("{\"maxItems\":0,\"sticker\":\"abcdefgh\"}".utf8))
            #expect(s.maxItems == 1)
            #expect(s.sticker == "abcd")
            #expect(NoteStyle.papers.count == 12)
            #expect(NoteStyle.papers.contains(0x00703C) && NoteStyle.papers.contains(0x7B1113), "school colors are offered")
        }

        // MARK: Storage and privacy

        @Test func testSafeFileNames() {
            #expect(Storage.safeName("Quiz 4: Ratios/Trends") == "Quiz 4 Ratios Trends")
            #expect(Storage.safeName("..hidden") == "hidden")
            #expect(Storage.safeName("  ", fallback: "file") == "file")
        }

        @Test func testDataStaysOnThisMacByDefault() {
            let c = Config()
            #expect(c.dataLocation == .thisMac)
            #expect(Storage.folder(for: .thisMac).path.contains("Library/Application Support/Listy"))
            #expect(c.canvasMode == .signIn, "sign in, no links or tokens to paste")
        }

        @Test func testICloudIsYourOwnDrive() {
            if let drive = Storage.iCloudDrive {
                #expect(drive.path.contains("Library/Mobile Documents/com~apple~CloudDocs"))
                #expect(Storage.folder(for: .iCloud).path.hasPrefix(drive.path))
            } else {
                #expect(Storage.folder(for: .iCloud) == Storage.folder(for: .thisMac))
            }
        }

        // MARK: Menu bar

        /// The focus timer wakes up once a second, just after its clock has changed.
        @Test func testTheFocusTimerTicksAsItsClockChanges() {
            #expect(abs(CookTimer.untilNextSecond(1500) - 1.02) < 0.0001)
            #expect(abs(CookTimer.untilNextSecond(1499.4) - 0.42) < 0.0001)
            for left in stride(from: 0.05, to: 4, by: 0.07) {
                let later = left - CookTimer.untilNextSecond(left)
                #expect(Int(later.rounded(.up)) == Int(left.rounded(.up)) - 1 || later <= 0, "\(left)")
            }
        }

        /// The timer's page fills the window until you open another page. (The timer itself goes on.)
        @Test func testTheTimersPageGivesWayToTheNextPage() {
            _ = NSApplication.shared
            let timer = CookTimer()
            let before = AppModel.shared.cook
            AppModel.shared.cook = timer
            defer {
                AppModel.shared.cook = before
                UserDefaults.standard.removeObject(forKey: "page")
            }
            timer.open(for: DeadlineGroup(entries: [SourceEntry(id: "pan", source: .manual, title: "Case study", start: Date())]))
            #expect(timer.showing)
            #expect(timer.ticketTitle == "Case study")
            AppModel.shared.open()
            #expect(timer.showing, "bringing the window back leaves it as it was")
            AppModel.shared.show(.calendar)
            #expect(!timer.showing, "another page")
            #expect(timer.ticketTitle == "Case study")
        }

        @Test func testTheMenuBarIconIsATemplateWithATick() {
            #expect(MenuBarIcon.image.isTemplate)
            #expect(MenuBarIcon.image.size == NSSize(width: 18, height: 18))
            let ticket = MenuBarIcon.ticket
            #expect(ticket.contains(NSPoint(x: 5, y: 7)), "paper")
            #expect(!ticket.contains(NSPoint(x: 8.35, y: 12)), "the check mark is cut out of it")
            #expect(NSRect(origin: .zero, size: MenuBarIcon.size).contains(ticket.bounds))
        }

        /// The About window names everyone whose recording asks for it, with links that open.
        @Test func testEveryoneIsThankedWithALink() {
            for t in About.sounds {
                #expect(!t.who.isEmpty)
                for w in t.who { #expect(URL(string: w.link)?.scheme == "https", "\(w.name)") }
                if let l = t.license { #expect(l.name.hasPrefix("CC BY") && l.link.hasPrefix("https://creativecommons.org/licenses/by/")) }
            }
            #expect(About.sounds.filter { $0.license != nil }.count == 3)
        }
    }
}
