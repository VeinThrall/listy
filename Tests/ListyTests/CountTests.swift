import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// The numbers and words on the pages: how many are due, late, on hold and done, and when.
    @MainActor
    struct CountTests {
        let tz = TimeZone(identifier: "Asia/Manila")!
        var cal: Calendar {
            var c = Calendar(identifier: .gregorian)
            c.timeZone = tz
            return c
        }

        func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
            cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
        }

        func task(_ id: String, _ title: String, _ start: Date, allDay: Bool = false, end: Date? = nil, kind: String = "Assignment",
                  done: Bool = false, undated: Bool = false, station: String? = nil) -> DeadlineGroup {
            var e = SourceEntry(id: id, source: .manual, title: title, start: start)
            e.allDay = allDay
            e.end = end
            e.kind = kind
            e.done = done
            e.undated = undated
            e.station = station
            return DeadlineGroup(entries: [e])
        }

        func withFolder(_ body: () throws -> Void) throws {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("listy-counts-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let before = Storage.demoFolder
            Storage.demoFolder = dir
            defer {
                Storage.demoFolder = before
                try? FileManager.default.removeItem(at: dir)
            }
            try body()
        }

        // MARK: How long is left

        /// An all-day task is due at midnight after its day, which isn't a day later.
        @Test func testAnAllDayTaskTomorrowIsADayAway() {
            let now = at(2026, 12, 23, 11, 50)
            func left(_ day: Int) -> String {
                Countdown.text(to: task("a", "Essay", at(2026, 12, day), allDay: true).due(cal: cal, now: now), now: now, cal: cal)
            }
            #expect(left(23) == "in 12 hours")
            #expect(left(24) == "in 1 day")
            #expect(left(25) == "in 2 days")
            #expect(left(22) == "12 hours late")
        }

        /// "Final exams, Dec 14 to 18" isn't late on the 15th.
        @Test func testAnExamWeekIsLateWhenItsOver() throws {
            try withFolder {
                let done = CompletionStore(demo: true)
                // (Google and the school's feed end it at midnight. The Mac's calendar ends it a second before.)
                for end in [at(2026, 12, 19), at(2026, 12, 18, 23, 59).addingTimeInterval(59)] {
                    let week = task("w", "Final exams", at(2026, 12, 14), allDay: true, end: end, kind: "Exam")
                    #expect(week.due(cal: cal, now: at(2026, 12, 10)) == at(2026, 12, 15), "it starts on the 14th")
                    #expect(week.due(cal: cal, now: at(2026, 12, 16, 9)) == at(2026, 12, 19))
                    #expect(Rail.missed(groups: [week], completions: done, cal: cal, now: at(2026, 12, 16, 9)).isEmpty)
                    #expect(Rail.missed(groups: [week], completions: done, cal: cal, now: at(2026, 12, 19, 9)).count == 1)
                }
                let one = task("o", "Final exam", at(2026, 12, 14), allDay: true, end: at(2026, 12, 14), kind: "Exam")
                #expect(one.due(cal: cal, now: at(2026, 12, 16)) == at(2026, 12, 15))
            }
        }

        /// An event from Friday evening to Sunday noon is on Saturday too, and says when it ends.
        @Test func testAnEventOfSeveralDays() {
            let camp = task("c", "Org camp", at(2026, 12, 18, 17), end: at(2026, 12, 20, 12), kind: "Event")
            var entry = SourceEntry(id: "google:1", source: .google, title: "Org camp", start: camp.start)
            entry.kind = "Event"
            entry.end = camp.end
            let g = DeadlineGroup(entries: [entry])
            #expect([17, 18, 19, 20, 21].filter { g.occurs(on: at(2026, 12, $0), cal: cal) } == [18, 19, 20])
            let fmt = Fmt(tz: tz)
            #expect(DetailSheet.when(g, fmt, cal: cal)?.contains("Sunday, December 20") == true)
            // One that ends at midnight isn't on the next day, and a task is only on the day it's due.
            entry.end = at(2026, 12, 19)
            #expect(!DeadlineGroup(entries: [entry]).occurs(on: at(2026, 12, 19), cal: cal))
            #expect(!camp.occurs(on: at(2026, 12, 19), cal: cal))
            let week = task("w", "Final exams", at(2026, 12, 14), allDay: true, end: at(2026, 12, 19), kind: "Exam")
            #expect(DetailSheet.when(week, fmt, cal: cal) == "Monday, December 14 – Friday, December 18 · All day")
            #expect(DetailSheet.when(task("o", "Exam", at(2026, 12, 14), allDay: true), fmt, cal: cal) == "Monday, December 14 · All day")
        }

        // MARK: How many

        /// What was due this afternoon is late and due today, and it's one task.
        @Test func testTheMenuBarCountsEachTaskOnce() {
            let a = task("a", "Quiz", at(2026, 12, 23, 15)), b = task("b", "Essay", at(2026, 12, 23, 23, 59)), c = task("c", "Lab", at(2026, 12, 20))
            #expect(MenuBarLabel.soon(today: [a, b], missed: [a, c]) == 3)
            #expect(MenuBarLabel.soon(today: [], missed: []) == 0)
        }

        /// Everything you put aside is in the list you bring it back from.
        @Test func testWhatYouPutAsideCanComeBack() throws {
            try withFolder {
                let done = CompletionStore(demo: true)
                let dated = task("a", "Quiz", Date().addingTimeInterval(86_400)), open = task("b", "Reading", Date(), undated: true)
                done.void(open)
                done.hold(dated, until: Date().addingTimeInterval(3 * 86_400))
                let aside = TaskListSheet.parked(groups: [dated], anytime: [open], completions: done)
                #expect(aside.map(\.title) == ["Quiz", "Reading"])
                done.release(open.taskKey)
                #expect(TaskListSheet.parked(groups: [dated], anytime: [open], completions: done).map(\.title) == ["Quiz"])
            }
        }

        // MARK: Reports

        /// The day and the week count what you finished, whenever it's due, and without a due date too.
        @Test func testReportsCountWhatYouFinished() throws {
            try withFolder {
                let done = CompletionStore(demo: true)
                let ahead = task("a", "Essay", Date().addingTimeInterval(9 * 86_400)), open = task("b", "Reading", Date(), undated: true)
                done.toggle(ahead, cal: cal, spike: false)
                done.toggle(open, cal: cal, spike: false)
                let day = Report.daily(groups: [ahead], anytime: [open], completions: done, cal: cal)
                #expect(day.served.map(\.title) == ["Essay", "Reading"])
                let week = Report.weekly(.sunday, groups: [ahead], anytime: [open], completions: done, config: Config(), cal: cal)
                #expect(week.tiles.first { $0.label == "Done" }?.value == "2")
                #expect(week.tiles.first { $0.label == "On time" }?.value == "100%")
                #expect(week.notes.contains { $0.label == "Best day" && $0.text.hasSuffix("you finished 2 tickets.") })
            }
        }

        /// Turned in at school there's no telling on which day, and it's never one that hasn't come yet.
        @Test func testTheBestDayIsOneYouTickedSomething() throws {
            try withFolder {
                let done = CompletionStore(demo: true)
                let friday = task("a", "Essay", at(2026, 12, 25, 15), done: true)
                let week = Report.weekly(.sunday, groups: [friday], completions: done, config: Config(), cal: cal, now: at(2026, 12, 22, 9))
                #expect(week.tiles.first { $0.label == "Done" }?.value == "1")
                #expect(!week.notes.contains { $0.label == "Best day" })
            }
        }

        /// Siri says the date with the day: "Friday" can be weeks away.
        @Test func testWhatsNextSaysTheDate() {
            let fmt = Fmt(tz: tz)
            #expect(NextUpIntent.when(task("a", "Quiz", at(2027, 1, 8, 15)), fmt).hasPrefix("Friday, Jan 8 at 3:00"))
            #expect(NextUpIntent.when(task("a", "Quiz", at(2027, 1, 8), allDay: true), fmt) == "Friday, Jan 8")
        }

        // MARK: Stations

        /// A task goes to the station you picked for it, whatever its words say.
        @Test func testThePickedStationWins() {
            var list = StationDef.defaults
            list.insert(contentsOf: [StationDef(id: "one", name: "New station", color: 0xD7ECE7), StationDef(id: "two", name: "New station", color: 0xD7ECE7)], at: 0)
            func station(_ picked: String?) -> String {
                Stations.station(for: task("a", "Print exam permit", at(2026, 12, 23), kind: "Deadline", station: picked), in: list).id
            }
            #expect(station(nil) == "exam")
            #expect(station("deadline") == "deadline")
            #expect(station("two") == "two")
            #expect(station("deleted") == "exam")
            #expect(!Stations.isExam(task("a", "Print exam permit", at(2026, 12, 23), kind: "Deadline", station: "deadline"), in: list))
            #expect(Stations.isExam(task("a", "Permit", at(2026, 12, 23), kind: "Exam", station: "exam"), in: list))
        }

        /// A comma you've just typed stays, and so do words changed somewhere else.
        @Test func testTypingAStationsWords() {
            #expect(StationRow.list(" lab, practical ,, long test") == ["lab", "practical", "long test"])
            #expect(StationRow.shown(["lab"], typed: "lab, ") == "lab, ")
            #expect(StationRow.shown(["lab", "quiz"], typed: "lab, ") == "lab, quiz")
            #expect(StationRow.shown(["lab", "quiz"], typed: nil) == "lab, quiz")
        }

        // MARK: Settings

        /// Another time zone: an all-day task stays on its day, and one with a time stays at its moment.
        @Test func testAnAllDayTaskKeepsItsDayInAnotherTimeZone() throws {
            try withFolder {
                var c = Config()
                c.soundEffects = false
                let settings = ConfigStore(demo: true, initial: c)
                defer { Sounds.enabled = true }
                let engine = SyncEngine(config: settings, google: GoogleAuth(config: settings), apple: AppleCalendarService(),
                                        session: CanvasSession(store: settings, demo: true), library: LibraryStore())
                var day = ManualTask(due: at(2026, 12, 25)), time = ManualTask(due: at(2026, 12, 25, 15))
                day.title = "Pay the org fee"
                day.allDay = true
                time.title = "Quiz"
                engine.saveManual(day)
                engine.saveManual(time)
                let york = TimeZone(identifier: "America/New_York")!
                engine.keepAllDay(from: tz, to: york)
                var there = Calendar(identifier: .gregorian)
                there.timeZone = york
                let moved = try #require(engine.manualTasks.first { $0.id == day.id }).due
                #expect(there.dateComponents([.year, .month, .day, .hour], from: moved) == DateComponents(year: 2026, month: 12, day: 25, hour: 0))
                #expect(engine.manualTasks.first { $0.id == time.id }?.due == at(2026, 12, 25, 15))
                // With iCloud Drive, your other Mac is told the new time zone too, and finds the task moved already.
                engine.keepAllDay(from: tz, to: york)
                #expect(engine.manualTasks.first { $0.id == day.id }?.due == moved)
                engine.keepAllDay(from: york, to: tz)
                #expect(engine.manualTasks.first { $0.id == day.id }?.due == at(2026, 12, 25))
                engine.keepAllDay(from: york, to: tz)
                #expect(engine.manualTasks.first { $0.id == day.id }?.due == at(2026, 12, 25), "going east too")
            }
        }

        /// After everything is deleted, nothing of what you'd started is left to be written down again.
        @Test func testWhatYouStartedIsForgottenWithTheRest() {
            let key = "firedTasks", mine = UserDefaults.standard.dictionary(forKey: "firedTasks")
            defer { UserDefaults.standard.set(mine, forKey: key) }
            UserDefaults.standard.set(["url:https://example.com/1": 1_800_000_000.0], forKey: key)
            let before = Storage.demoFolder
            Storage.demoFolder = FileManager.default.temporaryDirectory.appendingPathComponent("listy-counts-\(UUID().uuidString)")
            defer { Storage.demoFolder = before }
            let done = CompletionStore()
            #expect(done.fired.count == 1)
            UserDefaults.standard.removeObject(forKey: key)
            done.reload()
            #expect(done.fired.isEmpty)
        }
    }
}
