import AppKit
import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// What the rail, the notes, the reports, the menu bar and the receipts say. "Now" is Sunday, Dec 13, 2026, 1:05 PM in
    /// Manila.
    @MainActor
    struct SmallThingsTests {
        let tz = TimeZone(identifier: "Asia/Manila")!
        var cal: Calendar {
            var c = Calendar(identifier: .gregorian)
            c.timeZone = tz
            return c
        }

        /// A time in December 2026.
        func at(_ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
            cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h, minute: min))!
        }

        var now: Date { at(13, 13, 5) }

        func task(_ id: String, _ start: Date, title: String = "Essay", allDay: Bool = false, end: Date? = nil, kind: String = "Assignment",
                  undated: Bool = false, note: String? = nil, source: SourceKind = .manual) -> DeadlineGroup {
            var e = SourceEntry(id: id, source: source, title: title, start: start)
            e.allDay = allDay
            e.end = end
            e.kind = kind
            e.undated = undated
            e.note = note
            return DeadlineGroup(entries: [e])
        }

        @Test func testEveryTimeZoneIsInOnePartOfTheWorld() {
            #expect(ZonePart.all.flatMap(\.zones).sorted() == TimeZone.knownTimeZoneIdentifiers.sorted())
            #expect(ZonePart.all.first { $0.id == "Asia" }?.zones.contains("Asia/Manila") == true)
            #expect(Set(ZonePart.all.map(\.id)).count == ZonePart.all.count)
            #expect(ZonePart.city("Asia/Manila") == "Manila")
            #expect(ZonePart.city("America/Argentina/Buenos_Aires") == "Argentina, Buenos Aires")
            #expect(ZonePart.city("GMT") == "GMT")
        }

        func withFolder(_ body: () throws -> Void) throws {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("listy-small-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let before = Storage.demoFolder
            Storage.demoFolder = dir
            Sounds.enabled = false
            defer {
                Sounds.enabled = true
                Storage.demoFolder = before
                try? FileManager.default.removeItem(at: dir)
            }
            try body()
        }

        // MARK: On hold isn't late

        /// What you put off yourself isn't missed, on Today or in the reports.
        @Test func testOnHoldIsntMissed() throws {
            try withFolder {
                let held = task("manual:held", at(13, 9)), late = task("manual:late", at(13, 10)), all = [held, late]
                let done = CompletionStore(demo: true)
                done.hold(held, until: at(20))
                var c = Config()
                c.overviewRange = .week
                #expect(Overview.compute(groups: all, completions: done, config: c, cal: cal, now: now).missing.map(\.id) == ["manual:late"])
                #expect(Report.daily(groups: all, completions: done, cal: cal, now: now).slipped.map(\.id) == ["manual:late"])
                // Once the hold is over, it's late like any other.
                done.hold(held, until: at(13, 13))
                #expect(Overview.compute(groups: all, completions: done, config: c, cal: cal, now: now).missing.count == 2)
                #expect(Report.daily(groups: all, completions: done, cal: cal, now: now).slipped.count == 2)
            }
        }

        /// Your Done list says "No due date", not the day it was found.
        @Test func testDoneWithoutADueDate() throws {
            try withFolder {
                let done = CompletionStore(demo: true)
                let open = task("manual:open", now, undated: true), day = task("manual:day", at(18), allDay: true)
                done.toggle(open, cal: cal)
                done.toggle(day, cal: cal)
                #expect(done.items["manual:open"]?.undated == true)
                #expect(done.items["manual:day"]?.undated == nil)
                #expect(done.items["manual:day"]?.due == at(18), "its day, not the midnight after it")
            }
            let old = Data(#"[{"id": "a", "title": "Essay", "due": "2026-12-18T00:00:00Z", "completedAt": "2026-12-17T00:00:00Z"}]"#.utf8)
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .iso8601
            #expect(try dec.decode([CompletedTask].self, from: old).first?.undated == nil, "ticks from before still load")
        }

        // MARK: The rail

        @Test func testHowFarAwayIsNeverADayAndTwentyFourHours() {
            #expect(Rail.span(hours: 47.6) == "2D")
            #expect(Rail.span(hours: 23.7) == "1D")
            #expect(Rail.span(hours: -47.2) == "1D 23H")
        }

        /// The rail shows 14 days: something due on the whole of the last one is on it.
        @Test func testTheLastDayIsOnTheRail() throws {
            try withFolder {
                var c = Config()
                c.daysAhead = 14
                let last = task("manual:last", at(26), allDay: true), after = task("manual:after", at(27), allDay: true)
                let shown = Rail.tickets(groups: [last, after], completions: CompletionStore(demo: true), config: c, cal: cal, now: now)
                #expect(shown.map(\.id) == ["manual:last"])
            }
        }

        @Test func testSlidingAlongTheRail() {
            #expect(RailStretch.slid(from: 0, by: 1, fits: 3, of: 8) == 3)
            #expect(RailStretch.slid(from: 3, by: 1, fits: 3, of: 8) == 5, "the last ones, and no empty places")
            #expect(RailStretch.slid(from: 5, by: -1, fits: 3, of: 8) == 2)
            #expect(RailStretch.slid(from: 2, by: -1, fits: 3, of: 8) == 0)
            #expect(RailStretch.slid(from: 7, by: -1, fits: 3, of: 6) == 0, "some were done meanwhile")
            #expect(RailStretch.slid(from: 0, by: 1, fits: 3, of: 2) == 0)
        }

        /// The knobs go on from where the line is, also after you swiped it.
        @Test func testWhichTicketIsFirstOnTheRail() {
            let step = TicketView.width + RailStretch.gap
            #expect(RailStretch.first(slid: 0) == 0)
            #expect(RailStretch.first(slid: -30) == 0, "pulled past the start")
            #expect(RailStretch.first(slid: step * 3) == 3)
            #expect(RailStretch.first(slid: step * 3 + 5) == 3, "a sliver past it")
            #expect(RailStretch.first(slid: step * 2.5) == 3, "half a ticket isn't a whole one")
            // All the way to the end of eleven, where five fit with room to spare: the last five.
            let wide = RailStretch.length(tickets: 5) + 40
            #expect(RailStretch.fits(wide) == 5)
            #expect(RailStretch.first(slid: RailStretch.length(tickets: 11) - wide) == 6)
        }

        /// Pressed again while it's still moving, it goes on to the next place once it's there.
        @Test func testPressingTwiceQuickly() {
            let line = RailLine()
            func stop(_ n: Int) -> RailLine.Stop { RailLine.Stop(index: n, id: "t\(n)") }
            #expect(line.at == 0)
            #expect(line.head(for: stop(3)) == stop(3), "off it goes")
            #expect(line.at == 3, "the next press counts from there")
            #expect(line.head(for: stop(5)) == nil, "it can't turn while it's moving")
            #expect(line.at == 5)
            line.first = 3
            #expect(line.reached(stop(3)) == stop(5))
            #expect(line.reached(stop(5)) == nil)
            // There. From now on it's wherever you swipe it.
            line.first = 1
            #expect(line.at == 1)
            #expect(line.head(for: stop(4)) == stop(4))
            // On and back again before it was there.
            #expect(line.head(for: stop(5)) == nil)
            #expect(line.head(for: stop(4)) == nil)
            #expect(line.reached(stop(4)) == nil)
            #expect(line.head(for: stop(4)) == stop(4))
        }

        /// The last ticket at the end is done: the line closes up instead of leaving its place empty.
        @Test func testTheRailClosesUpAtItsEnd() {
            #expect(RailStretch.closed(at: 7, fits: 4, of: 10) == 6)
            #expect(RailStretch.closed(at: 3, fits: 4, of: 4) == 0, "all of them fit now")
            #expect(RailStretch.closed(at: 2, fits: 4, of: 0) == 0)
            #expect(RailStretch.closed(at: 2, fits: 4, of: 10) == nil, "there are more to its right")
        }

        /// With one station picked, an empty rail speaks for that station only.
        @Test func testAnEmptyRailForOneStation() {
            #expect(RailView.fromElsewhere(nil) == "Nothing from your calendars. The rest is on your notes.")
            #expect(RailView.fromElsewhere("Quiz") == "No quiz tickets from your calendars. The rest is on your notes.")
        }

        /// A school task that you'd also added yourself is a school task: its words aren't yours to change.
        @Test func testWhoseTaskItIs() {
            let mine = task("manual:essay", at(18), note: "a < b")
            var both = task("apple:essay", at(18), source: .apple)
            #expect(DeskPick.isMine(mine))
            both.entries += mine.entries
            #expect(!DeskPick.isMine(both))
        }

        // MARK: Today and the menu bar

        /// A shorter list makes the menu bar's window shorter, and its top stays at the menu bar.
        @Test func testTheMenuBarWindowIsAsTallAsTheTicket() {
            let window = NSRect(x: 900, y: 319, width: 348, height: 540)
            #expect(MenuBarWindow.snug(window, to: NSSize(width: 348, height: 434.4)) == NSRect(x: 900, y: 424, width: 348, height: 435))
            #expect(MenuBarWindow.snug(window, to: NSSize(width: 348, height: 540)) == nil, "it fits")
            #expect(MenuBarWindow.snug(window, to: NSSize(width: 348, height: 539.6)) == nil, "it fits, but for rounding")
            #expect(MenuBarWindow.snug(window, to: NSSize(width: 348, height: 600)) == nil, "macOS makes it taller")
            #expect(MenuBarWindow.snug(window, to: .zero) == nil, "not laid out yet")
            #expect(MenuBarWindow.snug(NSRect(x: 0, y: 0, width: 900, height: 800), to: NSSize(width: 348, height: 435)) == nil, "a picture of it")
        }

        /// Exams from Monday to Wednesday are on all three days.
        @Test func testAnExamWeekIsOnEachOfItsDays() {
            let exams = task("apple:exams", at(14), title: "Final exams", allDay: true, end: at(17), kind: "Exam", source: .apple)
            let week = GlanceDay.week(from: now, cal: cal, tasks: [exams], isDone: { _ in false }, isExam: { _ in true })
            #expect(week.map(\.count) == [0, 1, 1, 1, 0, 0, 0])
        }

        @Test func testTheMenuBarKnowsWhatsLeft() {
            #expect(MenuBarPanel.nothingWords(.next, late: 0) == "Nothing due. Enjoy the break.")
            #expect(MenuBarPanel.nothingWords(.next, late: 2) == "Nothing else is due.")
            #expect(MenuBarPanel.nothingWords(.late, late: 0) == "Nothing's late.")
            #expect(MenuBarPanel.rest(next: MenuBarPanel.shown + 2, anytime: 1) == 3)
            #expect(MenuBarPanel.rest(next: 1, anytime: 2) == 2, "the ones without a due date count too")
            #expect(MenuBarPanel.rest(next: 1, anytime: 0) == 0)
        }

        /// "Mark my next task done" is about the one you're on.
        @Test func testWhichTaskSiriMeans() {
            let missed = task("missed", at(12, 9)), next = task("next", at(14, 9)), later = task("later", at(15, 9)), anytime = task("anytime", now, undated: true)
            func means(_ open: [DeadlineGroup], timer: String? = nil, started: String? = nil) -> String? {
                ServeNextIntent.current(open: open, anytime: [anytime], timer: timer, started: { $0.id == started }, cal: cal, now: now)?.id
            }
            let all = [missed, next, later]
            #expect(means(all) == "next")
            #expect(means(all, started: "later") == "later")
            #expect(means(all, timer: "anytime", started: "later") == "anytime")
            #expect(means(all, timer: "gone") == "next")
            #expect(means([missed]) == "missed")
            #expect(means([]) == nil)
        }

        // MARK: The timer

        /// The next round isn't for a task that's done, and with nothing cooking the timer isn't for the last one you had on it.
        @Test func testTheTimerLetsGoOfADoneTask() throws {
            try withFolder {
                let done = CompletionStore(demo: true), timer = CookTimer()
                timer.completions = done
                let essay = task("essay", now)
                timer.begin(key: essay.taskKey, title: essay.title)
                done.toggle(essay, cal: cal)
                #expect(!timer.running)
                #expect(timer.ticketKey == nil)
                #expect(timer.ticketTitle == nil)
                timer.open(for: essay)
                #expect(timer.ticketKey == essay.taskKey)
                timer.open(for: nil)
                #expect(timer.ticketKey == nil, "it was never started")
                timer.begin(key: "gym", title: "Gym")
                timer.open(for: essay)
                #expect(timer.ticketKey == "gym", "one that's going keeps its task")
                timer.stop()
            }
        }

        /// Set the Mac's clock an hour back with the timer going, and it has as long to go as it had.
        @Test func testTheTimerGoesOnWhenTheClockIsSetBack() {
            let cook = CookTimer(minutes: 50)
            var clock = Date(timeIntervalSince1970: 1_800_000_000)
            cook.now = { clock }
            cook.start()
            clock += 600
            cook.tick()
            #expect(cook.left == 2400)
            clock -= 3599
            cook.tick()
            #expect(cook.left == 2400)
            clock += 60
            cook.tick()
            #expect(cook.left == 2340)
            clock += 2340
            cook.tick()
            #expect(cook.finished)
        }

        @Test func testTheTimerHasTheNewTitle() {
            let timer = CookTimer()
            timer.pick(key: "manual:a", title: "Essay")
            timer.rename("manual:b", to: "Quiz")
            #expect(timer.ticketTitle == "Essay", "it's on another task")
            timer.rename("manual:a", to: "Final essay")
            #expect(timer.ticketTitle == "Final essay")
        }

        // MARK: Receipts

        @Test func testAnAmountIsWhatItSays() {
            for (typed, cents) in [("₱1,200", 120_000), ("1,234,567.5", nil), ("PHP 85", 8_500), ("8.50 pesos", 850), ("999,999.99", 99_999_999)] as [(String, Int?)] {
                #expect(ReceiptFormat.cents(from: typed) == cents, "\(typed)")
            }
            for no in ["50+30", "-50", "20k", "8,50", "1,2,3", "3 for 50", "."] { #expect(ReceiptFormat.cents(from: no) == nil, "\(no)") }
        }

        /// Receipts print in the time zone from Settings, not the Mac's.
        @Test func testReceiptsAreInYourTimeZone() throws {
            var c = Config()
            c.soundEffects = false
            let usual = c
            c.timeZoneID = "Asia/Tokyo"
            defer {
                _ = ConfigStore(demo: true, initial: usual)
                Sounds.enabled = true
            }
            let store = ConfigStore(demo: true, initial: c)
            #expect(ReceiptFormat.zone == store.timeZone)
            let there = ReceiptFormat.time(now)
            #expect(there == ReceiptFormat.time(now, tz: TimeZone(identifier: "Asia/Tokyo")!))
            #expect(there != ReceiptFormat.time(now, tz: tz))
        }

        // MARK: The notes of earlier versions

        /// Notes you designed had a page and a file of their own. What you wrote on one is a task of yours now, once, and
        /// what only showed other pages' lists is gone, whatever it was made to look like.
        @Test func testWordsOnOldNotesBecomeTasks() throws {
            try withFolder {
                func note(_ id: String, _ content: String, _ text: String) -> String {
                    "{\"id\":\"\(id)\",\"content\":\"\(content)\",\"text\":\"\(text)\",\"onDesktop\":true,\"style\":{\"corner\":24,\"placement\":\"onTop\"}}"
                }
                let saved = [note("a", "upNext", ""), note("b", "upNext", "Milk\\nand eggs"), note("c", "focus", ""), note("d", "text", " \\n"),
                             note("e", "text", "Drink water ☺︎\\nOne ticket at a time."), note("f", "text", "Write anything here."), note("g", "text", "Bring a calculator")]
                let file = Storage.url(OldNotes.file)
                try Data("[\(saved.joined(separator: ","))]".utf8).write(to: file)
                let settings = ConfigStore(demo: true, initial: Config())
                let engine = SyncEngine(config: settings, apple: AppleCalendarService(), demo: true)
                OldNotes.bring(into: engine, cal: settings.calendar)
                #expect(engine.manualTasks.map(\.id) == ["manual:note-b", "manual:note-g"])
                #expect(engine.manualTasks.map(\.title) == ["Milk", "Bring a calculator"])
                #expect(engine.manualTasks.map(\.note) == ["and eggs", nil])
                #expect(engine.manualTasks.allSatisfy { $0.isUndated && $0.board != nil })
                #expect(ManualTaskFile.load().map(\.id) == ["manual:note-b", "manual:note-g"], "saved")
                #expect(!FileManager.default.fileExists(atPath: file.path), "and only then the old file goes")
                // An earlier Listy on another Mac saves it again (iCloud Drive).
                try Data("[\(saved.joined(separator: ","))]".utf8).write(to: file)
                OldNotes.bring(into: engine, cal: settings.calendar)
                #expect(engine.manualTasks.count == 2)
                #expect(!FileManager.default.fileExists(atPath: file.path))
            }
        }

        /// Half of it came in from iCloud Drive: it's left alone until it can be read.
        @Test func testOldNotesThatCantBeReadStay() throws {
            try withFolder {
                let file = Storage.url(OldNotes.file), broken = Data("[{ half of".utf8)
                try broken.write(to: file)
                let settings = ConfigStore(demo: true, initial: Config())
                let engine = SyncEngine(config: settings, apple: AppleCalendarService(), demo: true)
                OldNotes.bring(into: engine, cal: settings.calendar)
                #expect(engine.manualTasks.isEmpty)
                #expect(try Data(contentsOf: file) == broken)
            }
        }

        // MARK: Places

        /// "Delete everything" forgets where your papers were, also in memory.
        @Test func testPlacesAreForgotten() {
            let key = "deskPlaces", mine = UserDefaults.standard.data(forKey: "deskPlaces")
            defer {
                if let mine { UserDefaults.standard.set(mine, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
            }
            let places = DeskPlaces.shared
            places.set("test:a", DeskSpot(x: 1, y: 2))
            #expect(places.spot("test:a") != nil)
            places.forget()
            #expect(places.spot("test:a") == nil)
            #expect(UserDefaults.standard.data(forKey: key) == nil)
        }

        /// A day that was only offered, for a task without a due date, isn't its due date.
        @Test func testLookingAtDatesPicksNone() {
            let card = CardState(key: "manual:none")
            card.pickDue(task("manual:none", at(1), undated: true), cal: cal)
            #expect(card.due != nil)
            #expect(!card.hasPicked)
            card.due = at(20)
            #expect(card.hasPicked)
            card.pickDue(task("manual:a", at(18, 9)), cal: cal)
            #expect(card.due == at(18, 9), "one with a date starts from that")
        }
    }
}
