import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// A task stays one task, with everything you did with it: found in two places, or changed by you.
    @MainActor
    struct SameTaskTests {
        let tz = TimeZone(identifier: "Asia/Manila")!
        var cal: Calendar {
            var c = Calendar(identifier: .gregorian)
            c.timeZone = tz
            return c
        }

        func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
            cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
        }

        func entry(_ id: String, _ source: SourceKind, _ title: String, _ start: Date, kind: String = "Assignment", calendar: String? = nil) -> SourceEntry {
            var e = SourceEntry(id: id, source: source, title: title, start: start)
            e.kind = kind
            e.calendarID = calendar
            return e
        }

        func withFolder(_ body: () throws -> Void) throws {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("listy-same-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let before = Storage.demoFolder
            Storage.demoFolder = dir
            defer {
                Storage.demoFolder = before
                try? FileManager.default.removeItem(at: dir)
            }
            try body()
        }

        /// Listy with these tasks of your own, without sound.
        func withListy(_ tasks: [ManualTask], _ body: (SyncEngine, CompletionStore, ConfigStore) throws -> Void) throws {
            try withFolder {
                var c = Config()
                c.soundEffects = false
                let settings = ConfigStore(demo: true, initial: c)
                defer { Sounds.enabled = true }
                let engine = SyncEngine(config: settings, apple: AppleCalendarService(), demo: true)
                engine.loadDemoBoard(tasks)
                try body(engine, CompletionStore(demo: true), settings)
            }
        }

        // MARK: Found in two places

        /// A quiz that names no class is found again as one class's, and then another class has a quiz with the same name: that
        /// one gets a ticket of its own.
        @Test func testTwoClassesNeverShareATicket() {
            let day = at(2026, 12, 18, 9)
            var mine = entry("apple:2", .apple, "Quiz 3", day, kind: "Quiz", calendar: "b"), other = entry("apple:3", .apple, "Quiz 3", day, kind: "Quiz", calendar: "c")
            mine.course = "FDNACCT"
            other.course = "NSTP101"
            let groups = Grouper.group([entry("apple:1", .apple, "Quiz 3", day, kind: "Quiz", calendar: "a"), mine, other], cal: cal)
            #expect(groups.count == 2)
            #expect(groups.allSatisfy { Set($0.entries.compactMap(\.course)).count == 1 })
        }

        /// Two words out of three are the same, and still they're two things to do.
        @Test func testAlikeIsntTheSame() {
            let day = at(2026, 12, 18, 23, 59)
            func tickets(_ a: String, _ b: String) -> Int {
                Grouper.group([entry("apple:1", .apple, a, day), entry("manual:1", .manual, b, day)], cal: cal).count
            }
            #expect(tickets("Module 3 Quiz", "Module 3 Reflection") == 2)
            #expect(tickets("Case study", "Case study outline") == 1, "one says all that the other does")
            #expect(tickets("Reflection paper on ethics", "Ethics reflection paper") == 1)
        }

        /// A calendar has each thing once: two at the same time are two. In two calendars it can be the same one.
        @Test func testTwoInOneCalendarAreTwo() {
            let nine = at(2026, 12, 18, 9)
            func tickets(_ other: String) -> Int {
                Grouper.group([entry("apple:1", .apple, "Consultation", nine, kind: "Event", calendar: "school"),
                               entry("apple:2", .apple, "Consultation", nine, kind: "Event", calendar: other)], cal: cal).count
            }
            #expect(tickets("school") == 2)
            #expect(tickets("family") == 1)
        }

        @Test func testItGoesWithTheOneItsMostLike() throws {
            let day = at(2026, 12, 18, 23, 59)
            let both = [entry("apple:1", .apple, "Reading log", day), entry("apple:2", .apple, "Reading log reflection", day)]
            for list in [both, both.reversed()] {
                let groups = Grouper.group(list + [entry("manual:1", .manual, "Reading log reflection", day)], cal: cal)
                #expect(groups.count == 2)
                let typed = try #require(groups.first { $0.entries.contains { $0.source == .manual } })
                #expect(typed.lead.id == "apple:2")
            }
        }

        // MARK: The same task by another key

        /// What's there already stays, and what comes along goes under it: nothing you wrote is thrown away.
        @Test func testWhatsThereAlreadyStays() throws {
            try withFolder {
                Sounds.enabled = false
                defer { Sounds.enabled = true }
                let a = DeadlineGroup(entries: [entry("manual:a", .manual, "Essay", at(2026, 12, 18))])
                let b = DeadlineGroup(entries: [entry("manual:b", .manual, "Essay", at(2026, 12, 19))])
                let done = CompletionStore(demo: true)
                done.setNote(a, "Old words")
                done.setNote(b, "New words")
                done.logCooked(key: "manual:a", minutes: 25)
                done.carry(from: "manual:a", to: "manual:b")
                #expect(done.note(b) == "New words\nOld words")
                #expect(done.note(a) == nil)
                #expect(done.cookedMinutes("manual:b") == 25)
            }
        }

        /// Opening a note and closing it again writes nothing, so words from your other Mac stay.
        @Test func testAnUnchangedNoteIsntWritten() throws {
            try withFolder {
                let g = DeadlineGroup(entries: [entry("manual:a", .manual, "Essay", at(2026, 12, 18))])
                let done = CompletionStore(demo: true)
                var told = 0
                done.onChange = { told += 1 }
                done.setNote(g, "Two pages")
                done.setNote(g, " Two pages ")
                #expect(told == 1)
                done.setNote(g, nil)
                #expect(told == 2)
                #expect(done.note(g) == nil)
            }
        }

        // MARK: Tasks that repeat

        /// One that begins later than the rail looks is still in your tasks.
        @Test func testTheFirstDateIsAlwaysThere() {
            let now = at(2026, 12, 13)
            var t = ManualTask(id: "manual:gym", due: at(2027, 6, 1, 9))
            t.repeatRule = .weekly
            let dates = t.entries(stations: StationDef.defaults, until: at(2027, 1, 13), cal: cal, now: now)
            #expect(dates.map(\.start) == [at(2027, 6, 1, 9)])
        }

        /// Once a week instead of once: its steps go to the first date.
        @Test func testItStartsRepeating() throws {
            var t = ManualTask(id: "manual:gym", due: Date().addingTimeInterval(2 * 86_400))
            t.title = "Gym"
            try withListy([t]) { engine, done, settings in
                let was = try #require(engine.groups.first)
                #expect(was.taskKey == "manual:gym")
                done.addStep(was, "Pack shoes")
                done.setNote(was, "Locker 12")
                var weekly = t
                weekly.repeatRule = .weekly
                NewTaskSheet.change(t, to: weekly, engine: engine, completions: done, store: settings)
                let now = TaskNotes.group(for: weekly, engine: engine, completions: done, config: settings.config)
                #expect(now.taskKey.hasPrefix("manual:gym@"))
                #expect(done.steps(now).map(\.text) == ["Pack shoes"])
                #expect(done.note(now) == "Locker 12")
            }
        }

        /// Every Tuesday instead of every Monday: what's written on the third Monday is on the third Tuesday, and goes back with it.
        @Test func testEveryDateKeepsItsWords() throws {
            var t = ManualTask(id: "manual:gym", due: Date().addingTimeInterval(2 * 86_400))
            t.title = "Gym"
            t.repeatRule = .weekly
            try withListy([t]) { engine, done, settings in
                let third = try #require(TaskNotes.groups(for: t, engine: engine).dropFirst(2).first)
                done.addStep(third, "Pack shoes")
                done.setNote(third, "Locker 12")
                var later = t
                later.due = t.due.addingTimeInterval(86_400)
                NewTaskSheet.change(t, to: later, engine: engine, completions: done, store: settings)
                let now = TaskNotes.groups(for: later, engine: engine)
                #expect(now.map { done.steps($0).map(\.text) }.prefix(4) == [[], [], ["Pack shoes"], []])
                #expect(now.compactMap { done.note($0) } == ["Locker 12"])
                NewTaskSheet.change(later, to: t, engine: engine, completions: done, store: settings)
                #expect(done.steps(third).map(\.text) == ["Pack shoes"] && done.note(third) == "Locker 12")
            }
        }

        /// It stops repeating: the date that's next stays, not the first one there ever was.
        @Test func testItStopsRepeating() throws {
            var t = ManualTask(id: "manual:gym", due: Date().addingTimeInterval(-20 * 86_400))
            t.title = "Gym"
            t.repeatRule = .weekly
            try withListy([t]) { engine, done, settings in
                let next = try #require(settings.calendar.date(byAdding: .day, value: 21, to: t.due))
                let was = TaskNotes.group(for: t, engine: engine, completions: done, config: settings.config)
                #expect(was.start == next)
                done.addStep(was, "Pack shoes")
                var once = t
                once.repeatRule = nil
                NewTaskSheet.change(t, to: once, engine: engine, completions: done, store: settings)
                #expect(engine.manualTask(id: t.id)?.due == next)
                let now = try #require(engine.groups.first { $0.taskKey == "manual:gym" })
                #expect(done.steps(now).map(\.text) == ["Pack shoes"])
            }
        }

        /// It stops repeating, and the only date there was is done already: it stays done, with what you wrote on it.
        @Test func testWhatsDoneStaysDoneWhenItStopsRepeating() throws {
            var t = ManualTask(id: "manual:gym", due: Date().addingTimeInterval(200 * 86_400))
            t.title = "Gym"
            t.repeatRule = .weekly
            try withListy([t]) { engine, done, settings in
                let only = try #require(engine.groups.first)
                #expect(engine.groups.count == 1)
                done.setNote(only, "Locker 12")
                done.toggle(only, cal: settings.calendar)
                var once = t
                once.repeatRule = nil
                NewTaskSheet.change(t, to: once, engine: engine, completions: done, store: settings)
                let now = try #require(engine.groups.first)
                #expect(now.taskKey == "manual:gym" && now.start == only.start)
                #expect(done.isDone(now) && done.note(now) == "Locker 12")
            }
        }

        /// 11:59 PM in Manila is the next day in Tokyo. What you ticked stays ticked.
        @Test func testAnotherTimeZoneKeepsTheTicks() throws {
            let today = cal.startOfDay(for: Date())
            var t = ManualTask(id: "manual:log", due: cal.date(bySettingHour: 23, minute: 59, second: 0, of: cal.date(byAdding: .day, value: -3, to: today)!)!)
            t.title = "Reading log"
            t.repeatRule = .daily
            try withListy([t]) { engine, done, settings in
                let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
                let before = engine.groups.map(\.taskKey), first = try #require(engine.groups.first)
                #expect(before.count > 5)
                done.toggle(first, cal: cal)
                engine.keepAllDay(from: tz, to: tokyo)
                settings.config.timeZoneID = "Asia/Tokyo"
                defer { settings.config.timeZoneID = "Asia/Manila" }
                engine.regroup()
                #expect(engine.groups.map(\.taskKey) == before)
                #expect(engine.groups.filter { done.isDone($0) }.map(\.start) == [first.start])
                // Your other Mac does the same with the same file, and nothing changes any more.
                engine.keepAllDay(from: tz, to: tokyo)
                #expect(engine.groups.map(\.taskKey) == before)
                // On another day, it's counted where you are.
                let kept = try #require(engine.manualTask(id: t.id))
                #expect(kept.zone == "Asia/Manila")
                let there = settings.calendar
                #expect(TaskDates.moved(kept, to: kept.due.addingTimeInterval(3 * 86_400), shown: kept.due, cal: there).zone == nil)
                let sooner = TaskDates.moved(kept, to: kept.due.addingTimeInterval(-3600), shown: kept.due, cal: there)
                #expect(sooner.zone == "Asia/Manila", "only another time")
                #expect(sooner.due == kept.due.addingTimeInterval(-3600))
            }
        }

        /// A note stands for the next date. One you missed is only shown when nothing's coming.
        @Test func testANoteShowsTheNextDate() {
            let now = at(2026, 12, 13, 13)
            func date(_ id: String, _ start: Date, allDay: Bool = false) -> DeadlineGroup {
                var e = entry(id, .manual, "Gym", start)
                e.allDay = allDay
                return DeadlineGroup(entries: [e])
            }
            let missed = date("missed", at(2026, 12, 6, 9)), today = date("today", at(2026, 12, 13), allDay: true), later = date("later", at(2026, 12, 20, 9))
            #expect(TaskNotes.next([missed, later], now: now)?.id == later.id)
            #expect(TaskNotes.next([missed, today, later], now: now)?.id == today.id, "an all-day one isn't over yet")
            #expect(TaskNotes.next([missed], now: now)?.id == missed.id)
            #expect(TaskNotes.next([], now: now) == nil)
        }

        @Test func testANoteSaysADateThatsLongPast() {
            let now = at(2026, 12, 13, 13)
            func says(_ d: Date) -> String? { TaskNotes.dueText(ManualTask(due: d), tz: tz, now: now) }
            #expect(says(at(2026, 12, 16, 18))?.uppercased() == "WED 6:00 PM")
            #expect(says(at(2026, 12, 9, 18)) == "Dec 9", "not Wed, which is still to come")
            #expect(says(at(2026, 12, 28, 18)) == "Dec 28")
        }

        // MARK: Updates

        /// When your calendars can't be read, what's shown is as old as it was.
        @Test func testNothingReadIsNoUpdate() {
            #expect(SyncEngine.isUpdate([.apple: .ok(3)]))
            #expect(!SyncEngine.isUpdate([.apple: .error("Not allowed")]))
            #expect(SyncEngine.isUpdate([.apple: .off]), "only your own tasks")
            #expect(SyncEngine.isUpdate([:]))
        }

        /// The calendars you picked were deleted: that isn't "nothing on them".
        @Test func testCalendarsThatAreGone() {
            #expect(AppleCalendarService.isGone(["a", "b"], there: ["c"]))
            #expect(!AppleCalendarService.isGone(["a", "b"], there: ["b", "c"]), "one is still there")
            #expect(!AppleCalendarService.isGone([], there: ["c"]), "none picked is all of them")
            #expect(!AppleCalendarService.isGone(["a"], there: []), "nothing could be read yet")
        }
    }
}
