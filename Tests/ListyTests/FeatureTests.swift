import AppKit
import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Checks of the newer features: work with no due date, Exam Prep, sticky notes and storage.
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

        // MARK: Exam Prep

        @Test func testRecordingKinds() {
            #expect(Recordings.kind(of: URL(string: "https://dlsu.zoom.us/rec/play/abc")!) == "Zoom recording")
            #expect(Recordings.kind(of: URL(string: "https://www.youtube.com/watch?v=abc")!) == "YouTube")
            #expect(Recordings.kind(of: URL(string: "https://vimeo.com/123")!) == "Vimeo")
            #expect(Recordings.kind(of: URL(string: "https://www.loom.com/share/abc")!) == "Loom")
            #expect(Recordings.kind(of: URL(string: "https://dlsu.instructure.com/files/lecture.mp4")!) != nil)
            #expect(Recordings.kind(of: URL(string: "https://dlsu.instructure.com/courses/1/pages/syllabus")!) == nil)
        }

        /// The way AnimoSpace writes links in its calendar, and plain addresses.
        @Test func testRecordingsInATasksInstructions() {
            let found = Recordings.found(in: """
            Watch [Week 9 class] (https://dlsu.zoom.us/rec/share/abc), then https://youtu.be/xyz.
            The slides: [Week 9 slides](https://dlsu.instructure.com/courses/1/files/3). [Recorded review](https://files.example/9)
            Again: https://youtu.be/xyz
            """)
            #expect(found.map(\.url.absoluteString) == ["https://dlsu.zoom.us/rec/share/abc", "https://youtu.be/xyz", "https://files.example/9"])
            #expect(found.map(\.title) == ["Week 9 class", "YouTube", "Recorded review"])
            #expect(Recordings.found(in: "http://dlsu.zoom.us/rec/share/abc").isEmpty, "never over plain http")
        }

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

        @Test func testPrepPackFromSampleClasses() throws {
            let dated = Demo.dated(cal: cal)
            let quiz = try #require(Grouper.group(dated, cal: cal).first { $0.title.hasPrefix("Quiz 4") })
            let p = PrepBuilder.build(group: quiz, mail: dated.filter { $0.source == .gmail }, headsUpDays: 3, cal: cal)
            #expect(p.news.count == 1, "the email about it, and not the one about NSTP")
            #expect(p.recordings.count == 2)
            #expect(p.coverage.contains { $0.contains("Chapters 5 and 6") })
            let sheet = PrepBuilder.sheet(p, fmt: Fmt(tz: tz))
            #expect(sheet.hasPrefix("# Quiz 4: Ratio Analysis"))
        }

        /// A deadline that an email is about isn't when the email came.
        @Test func testNewsSaysWhenTheEmailCame() {
            var quiz = SourceEntry(id: "q", source: .canvas, title: "Quiz 4", start: at(2026, 12, 18))
            quiz.course = "FDNACCT"
            var mail = SourceEntry(id: "gmail:1", source: .gmail, title: "Quiz 4 reminders", start: at(2026, 12, 18))
            mail.course = "FDNACCT"
            mail.sent = at(2026, 12, 10)
            var older = mail
            older.id = "gmail:2"
            older.sent = nil
            let news = PrepBuilder.build(group: DeadlineGroup(entries: [quiz]), mail: [older, mail], headsUpDays: 3, cal: cal).news
            #expect(news.map(\.posted) == [at(2026, 12, 10), nil], "one from before Listy kept that has no date")
        }

        /// AnimoSpace writes a link as "[its name] (its address)". Only the name is shown, and it still counts as a recording.
        @Test func testLinksInInstructionsAreShownByName() {
            let words = "Coverage: [Chapters 5 and 6] (https://dlsu.instructure.com/files/1?wrap=1) only.\n[Week 9 class] (https://dlsu.zoom.us/rec/share/abc)"
            #expect(Rail.plain(words) == "Coverage: Chapters 5 and 6 only.\nWeek 9 class")
            #expect(Rail.plain("Bring [two] (or three) pens") == "Bring [two] (or three) pens")
            var quiz = SourceEntry(id: "q", source: .canvas, title: "Quiz 4", start: at(2026, 12, 18))
            quiz.note = words
            let p = PrepBuilder.build(group: DeadlineGroup(entries: [quiz]), mail: [], headsUpDays: 3, cal: cal)
            #expect(p.coverage == ["Coverage: Chapters 5 and 6 only."])
            #expect(p.recordings.map(\.title) == ["Week 9 class"])
        }

        /// The cards that are looked at before a release show tasks that the sample data has.
        @Test func testTheSampleCardsHaveTheirTasks() {
            let keys = Grouper.group(Demo.dated(cal: cal), cal: cal).map(\.taskKey)
            #expect(keys.contains(CardFrames.keys[0]))
            #expect(keys.contains(CardFrames.keys[3]))
        }

        /// A task with no course isn't about every email that has none either.
        @Test func testNewsWithoutACourseIsntAboutEverything() {
            let quiz = SourceEntry(id: "q", source: .canvas, title: "Quiz 4", start: at(2026, 12, 18))
            let fee = SourceEntry(id: "gmail:1", source: .gmail, title: "Org fee", start: at(2026, 12, 17))
            #expect(PrepBuilder.build(group: DeadlineGroup(entries: [quiz]), mail: [fee], headsUpDays: 3, cal: cal).news.isEmpty)
        }

        /// The files earlier versions downloaded stay, and the sheet names them.
        @Test func testThePrepSheetIsSavedBesideWhatsThere() throws {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("listy-prep-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: dir) }
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data("reviewer".utf8).write(to: dir.appendingPathComponent("Reviewer.pdf"))
            let quiz = SourceEntry(id: "q", source: .canvas, title: "Quiz 4", start: at(2026, 12, 18))
            let p = PrepBuilder.build(group: DeadlineGroup(entries: [quiz]), mail: [], headsUpDays: 3, cal: cal)
            for _ in 0..<2 { try PrepSaver.write(p, to: dir, fmt: Fmt(tz: tz)) }
            let sheet = try String(contentsOf: dir.appendingPathComponent(PrepSaver.sheetName), encoding: .utf8)
            #expect(sheet.contains("- Reviewer.pdf"))
            #expect(!sheet.contains("- " + PrepSaver.sheetName))
            #expect(try Data(contentsOf: dir.appendingPathComponent("Reviewer.pdf")) == Data("reviewer".utf8))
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
            #expect(!start.contains(where: \.onDesktop), "your tasks are on the desktop already")
        }

        @Test func testTheStarterOnTheDesktopIsPutAwayOnce() throws {
            let name = "listy-notes-\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: name))
            defer { defaults.removePersistentDomain(forName: name) }
            // (As versions before this one left it, in either yellow.)
            var saved = StickyNote.starters
            saved[0].onDesktop = true
            var older = saved[0]
            older.id = "older"
            older.style.paper = 0xFFF0A3
            older.frame = NoteFrame(NSRect(x: 40, y: 60, width: 250, height: 230))
            // One you've restyled, and other notes, are yours: they stay.
            var restyled = saved[0]
            restyled.id = "restyled"
            restyled.style.paper = 0xDCE8F7
            let timer = StickyNote(content: .focus)
            saved += [older, restyled, timer]
            let first = NotesStore.brought(saved, defaults: defaults)
            #expect(first.map(\.id) == saved.map(\.id), "none is thrown away")
            #expect(first.filter(\.onDesktop).map(\.id) == ["restyled", timer.id])
            // Put back on the desktop by hand, it stays there.
            var back = first
            back[0].onDesktop = true
            #expect(NotesStore.brought(back, defaults: defaults) == back)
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
