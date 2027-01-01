import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Days further off than Listy looks: nothing there may look like nothing's on, and nothing you add may seem lost.
    @MainActor
    struct FarDaysTests {
        let cal: Calendar = {
            var c = Calendar(identifier: .gregorian)
            c.timeZone = TimeZone(identifier: "Asia/Manila")!
            return c
        }()

        func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))! }

        func withFolder(_ body: () throws -> Void) throws {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("listy-far-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let before = Storage.demoFolder
            Storage.demoFolder = dir
            defer {
                Storage.demoFolder = before
                try? FileManager.default.removeItem(at: dir)
            }
            try body()
        }

        /// Exam Prep and Today show the exams of the next 45 days, so those days have to be read, however few you look ahead.
        @Test func testExamsAreReadAsFarAsTheyAreShown() {
            let now = at(2026, 12, 31, 15)
            var c = Config()
            for days in [7, 30, 90] {
                c.daysAhead = days
                let read = SyncEngine.reach(c, cal: cal, now: now)
                #expect(read.end >= now.addingTimeInterval(45 * 86_400))
                #expect(read.end >= now.addingTimeInterval(Double(days) * 86_400))
            }
            #expect(SyncEngine.reach(c, cal: cal, now: now).start <= at(2026, 12, 17))
        }

        /// What Today counts is read as well, also a whole term.
        @Test func testAllThatIsCountedIsRead() {
            let now = at(2026, 12, 31, 15)
            var c = Config()
            c.overviewRange = .term
            c.termStart = at(2026, 9, 7)
            c.termEnd = at(2027, 4, 30)
            let read = SyncEngine.reach(c, cal: cal, now: now)
            #expect(read.start <= at(2026, 9, 7))
            #expect(read.end >= at(2027, 4, 30))
        }

        /// "This term" counts a task that repeats from the term's first day, not only the last two months of it, and its weeks
        /// are in the calendar as far back as you look.
        @Test func testARepeatingTaskCountsForTheWholeTerm() throws {
            try withFolder {
                let today = cal.startOfDay(for: Date())
                func day(_ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: today)! }
                var c = Config()
                c.soundEffects = false
                c.appleEnabled = false
                c.overviewRange = .term
                c.termStart = day(-100)
                c.termEnd = day(5)
                let settings = ConfigStore(demo: true, initial: c)
                let engine = SyncEngine(config: settings, apple: AppleCalendarService(), demo: true), done = CompletionStore(demo: true)
                engine.completions = done
                var log = ManualTask(due: day(-98).addingTimeInterval(20 * 3600))
                log.title = "Reading log"
                log.repeatRule = .weekly
                engine.saveManual(log)
                let first = try #require(engine.groups.first { $0.start > day(-92) && $0.start < day(-90) }, "its second date is there")
                done.toggle(first, cal: cal)
                let counted = Overview.compute(groups: engine.groups, completions: done, config: c, cal: cal)
                #expect(counted.completed.count == 1)
                #expect(counted.total == 15)
            }
        }

        /// A new Listy goes by the Mac's own time. (It was always Manila's: "3 pm" came at another hour anywhere else.)
        @Test func testANewListyGoesByTheMacsTime() {
            let zone = TimeZone(identifier: "America/New_York")!
            #expect(Config.fresh(zone).timeZoneID == "America/New_York")
            #expect(Config.fresh().timeZoneID == TimeZone.current.identifier)
            #expect(ConfigStore(demo: true, initial: Config.fresh(zone)).timeZone == zone)
        }

        /// The calendar goes to any week, and a task of yours that repeats is on it there too.
        @Test func testTheCalendarHasWhatsOnAFarWeek() throws {
            try withFolder {
                var c = Config()
                c.soundEffects = false
                c.appleEnabled = false
                let settings = ConfigStore(demo: true, initial: c)
                defer { Sounds.enabled = true }
                let engine = SyncEngine(config: settings, apple: AppleCalendarService())
                var weekly = ManualTask(due: Date().addingTimeInterval(86_400))
                weekly.title = "Reflection"
                weekly.repeatRule = .weekly
                engine.saveManual(weekly)
                let here = settings.calendar
                func week(_ days: Int) -> DateInterval { here.dateInterval(of: .weekOfYear, for: Date().addingTimeInterval(Double(days) * 86_400))! }
                #expect(engine.further(week(7)) == nil, "next week was read with everything else")
                let far = week(210)
                let there = try #require(engine.further(far)).filter { far.contains($0.start) }
                #expect(there.map(\.title) == ["Reflection"])
                // The page keeps it, and looks again when something changed.
                let kept = FarDays()
                #expect(kept.groups(far, engine: engine, store: settings)?.contains { far.contains($0.start) } == true)
                engine.deleteManual(id: weekly.id)
                #expect(kept.groups(far, engine: engine, store: settings)?.isEmpty == true)
                #expect(kept.groups(week(7), engine: engine, store: settings) == nil)
            }
        }

        /// A new event is on the day you're looking at, not today.
        @Test func testANewEventIsOnTheDayYoureLookingAt() {
            let now = at(2026, 12, 31, 15).addingTimeInterval(60)
            #expect(SyncEngine.newStart(on: at(2027, 2, 3, 22), cal: cal, now: now) == at(2027, 2, 3, 9))
            #expect(SyncEngine.newStart(on: at(2026, 12, 31, 8), cal: cal, now: now) == at(2026, 12, 31, 16))
            #expect(SyncEngine.newStart(on: nil, cal: cal, now: now) == at(2026, 12, 31, 16))
        }

        /// A task that's far off is in the calendar but not on the rail yet, and Listy says from when it is.
        @Test func testATaskFarOffSaysWhenItsOnYourList() {
            let now = at(2026, 12, 31, 15)
            var t = ManualTask(due: at(2027, 3, 16, 9))
            #expect(NewTask.later(t, daysAhead: 30, cal: cal, now: now) == "On your list from Feb 15, 2027")
            #expect(NewTask.later(t, daysAhead: 90, cal: cal, now: now) == nil, "you look further ahead than that")
            t.due = at(2027, 1, 29, 9)
            #expect(NewTask.later(t, daysAhead: 30, cal: cal, now: now) == nil, "it's there today")
            t.due = at(2027, 1, 30, 9)
            #expect(NewTask.later(t, daysAhead: 30, cal: cal, now: now) == "On your list from Jan 1, 2027")
            t.noDueDate = true
            #expect(NewTask.later(t, daysAhead: 30, cal: cal, now: now) == nil)
        }

        /// What it says is the first day the list really has it, for a day's task, one at a time, and one at midnight.
        @Test func testItsOnTheListFromTheDayItSays() throws {
            try withFolder {
                var c = Config()
                let made = at(2026, 12, 31, 15), done = CompletionStore(demo: true)
                for (hour, allDay) in [(9, false), (0, false), (23, false), (0, true)] {
                    for days in [7, 30] {
                        c.daysAhead = days
                        for ahead in (days - 2)...(days + 3) {
                            var t = ManualTask(due: cal.date(byAdding: .day, value: ahead, to: at(2026, 12, 31, hour))!)
                            t.title = "Reflection"
                            t.allDay = allDay
                            let g = DeadlineGroup(entries: [t.entry(stations: Stations.list(c), at: t.due, id: t.id)])
                            // The first day it's there, looking at noon on each (and right now).
                            let first = (0...5).first { n in
                                let when = n == 0 ? made : cal.date(byAdding: .day, value: n, to: at(2026, 12, 31, 12))!
                                return !Rail.tickets(groups: [g], completions: done, config: c, cal: cal, now: when).isEmpty
                            }
                            let said = NewTask.later(t, daysAhead: days, cal: cal, now: made)
                            #expect(said == first.flatMap { $0 == 0 ? nil : "On your list from Jan \($0), 2027" }, "\(ahead) days ahead of \(days), at \(hour)")
                        }
                    }
                }
            }
        }
    }
}
