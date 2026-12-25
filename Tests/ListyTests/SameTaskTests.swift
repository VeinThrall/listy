import EventKit
import Foundation
import Testing
@testable import Listy

/// Google calendars that aren't real, with everything in them. (It doesn't sort out Listy's own first, like Google does.)
private actor PretendGoogle: GoogleCopies {
    private(set) var there: [String: [GEvent]]
    private var made = 0

    init(_ there: [String: [GEvent]]) { self.there = there }

    func names(_ calendar: String) -> [String] { (there[calendar] ?? []).compactMap(\.summary).sorted() }

    func events(calendarID: String, from: Date, to: Date, extra: [URLQueryItem]) async throws -> [GEvent] { there[calendarID] ?? [] }

    func insert(_ calendarID: String, _ ev: GEventWrite) async throws -> GEvent {
        made += 1
        let new = event("made \(made)", ev)
        there[calendarID, default: []].append(new)
        return new
    }

    func patch(_ calendarID: String, _ eventID: String, _ ev: GEventWrite) async throws -> GEvent {
        let new = event(eventID, ev)
        there[calendarID] = (there[calendarID] ?? []).map { $0.id == eventID ? new : $0 }
        return new
    }

    func delete(_ calendarID: String, _ eventID: String) async throws { there[calendarID]?.removeAll { $0.id == eventID } }

    private func event(_ id: String, _ ev: GEventWrite) -> GEvent {
        GEvent(id: id, status: "confirmed", summary: ev.summary, description: ev.description, htmlLink: nil, start: ev.start, end: ev.end,
               extendedProperties: ev.extendedProperties)
    }
}

/// A calendar on the Mac that isn't real.
private final class PretendCalendar: EventBox {
    var events: [EKEvent]
    var saved = 0

    init(_ events: [EKEvent]) { self.events = events }

    func save(_ event: EKEvent, span: EKSpan, commit: Bool) throws { saved += 1 }
    func remove(_ event: EKEvent, span: EKSpan, commit: Bool) throws { events.removeAll { $0 === event } }
    func commit() throws {}
    func reset() {}
}

extension ListyUnitTests {
    /// A task stays one task, with everything you did with it: found in two places, emailed about twice, or changed by you.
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
                let engine = SyncEngine(config: settings, google: GoogleAuth(config: settings), apple: AppleCalendarService(),
                                        school: SchoolCalendar(store: settings, demo: true), demo: true)
                engine.loadDemoBoard(tasks)
                try body(engine, CompletionStore(demo: true), settings)
            }
        }

        // MARK: Found in two places

        /// Two words out of three are the same, and still they're two things to do.
        @Test func testAlikeIsntTheSame() {
            let day = at(2026, 12, 18, 23, 59)
            func tickets(_ a: String, _ b: String) -> Int {
                Grouper.group([entry("canvas:1", .canvas, a, day), entry("gmail:1", .gmail, b, day)], cal: cal).count
            }
            #expect(tickets("Module 3 Quiz", "Module 3 Reflection") == 2)
            #expect(tickets("Case study", "Case study outline") == 1, "one says all that the other does")
            #expect(tickets("Reflection paper on ethics", "Ethics reflection paper") == 1)
        }

        /// A calendar has each thing once: two at the same time are two. In two calendars it can be the same one.
        @Test func testTwoInOneCalendarAreTwo() {
            let nine = at(2026, 12, 18, 9)
            func tickets(_ other: String) -> Int {
                Grouper.group([entry("google:1", .google, "Consultation", nine, kind: "Event", calendar: "school"),
                               entry("google:2", .google, "Consultation", nine, kind: "Event", calendar: other)], cal: cal).count
            }
            #expect(tickets("school") == 2)
            #expect(tickets("family") == 1)
        }

        @Test func testItGoesWithTheOneItsMostLike() throws {
            let day = at(2026, 12, 18, 23, 59)
            let both = [entry("canvas:1", .canvas, "Reading log", day), entry("canvas:2", .canvas, "Reading log reflection", day)]
            for list in [both, both.reversed()] {
                let groups = Grouper.group(list + [entry("gmail:1", .gmail, "Reading log reflection", day)], cal: cal)
                #expect(groups.count == 2)
                let mail = try #require(groups.first { $0.entries.contains { $0.source == .gmail } })
                #expect(mail.lead.id == "canvas:2")
            }
        }

        // MARK: Emailed about twice

        /// The ticket goes by the newer email from then on, and what you did with it comes along.
        @Test func testASecondEmailKeepsWhatYouDid() throws {
            try withFolder {
                Sounds.enabled = false
                defer { Sounds.enabled = true }
                let day = at(2026, 12, 18, 17)
                let old = entry("gmail:old", .gmail, "Org fee", day), new = entry("gmail:new", .gmail, "Org fee", day)
                let done = CompletionStore(demo: true)
                let before = DeadlineGroup(entries: [old]), after = DeadlineGroup(entries: [new, old])
                done.addStep(before, "Ask for the receipt")
                done.setNote(before, "Room 5")
                done.toggle(before, cal: cal)
                #expect(!done.isDone(after))
                done.adopt([after])
                #expect(done.isDone(after))
                #expect(done.steps(after).map(\.text) == ["Ask for the receipt"])
                #expect(done.note(after) == "Room 5")
                #expect(done.spike.map(\.id) == ["gmail:new"])
                #expect(done.items.count == 1, "it isn't done twice")
                // Read again from the folder it's the same.
                #expect(CompletionStore(demo: true).isDone(after))
            }
        }

        /// The older email still has a ticket of its own: then nothing is taken from it.
        @Test func testAnotherTicketKeepsItsOwn() throws {
            try withFolder {
                Sounds.enabled = false
                defer { Sounds.enabled = true }
                let old = entry("gmail:old", .gmail, "Org fee", at(2026, 12, 18, 17)), new = entry("gmail:new", .gmail, "Org fee", at(2026, 12, 18, 17))
                let done = CompletionStore(demo: true)
                done.toggle(DeadlineGroup(entries: [old]), cal: cal)
                done.adopt([DeadlineGroup(entries: [new, old]), DeadlineGroup(entries: [old])])
                #expect(done.isDone(key: "gmail:old"))
                #expect(!done.isDone(key: "gmail:new"))
            }
        }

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
                #expect(done.note(b) == "New words")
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

        // MARK: Copies in your calendars

        @Test func testWhatsCopiedIntoYourCalendar() {
            let now = at(2026, 12, 13, 13)
            func e(_ id: String, _ start: Date, course: String = "FDNACCT", allDay: Bool = false, kind: String = "Assignment", done: Bool = false) -> SourceEntry {
                var e = entry(id, .canvas, "Essay", start, kind: kind)
                e.course = course
                e.allDay = allDay
                e.done = done
                return e
            }
            let list = [
                e("next", at(2026, 12, 14, 9)), e("today", at(2026, 12, 13), allDay: true), e("over", at(2026, 12, 13, 9)),
                e("yesterday", at(2026, 12, 12), allDay: true), e("done", at(2026, 12, 15), done: true),
                e("class", at(2026, 12, 15, 9), kind: "Event"), e("hidden", at(2026, 12, 15, 9), course: "NSTP101")
            ]
            #expect(CanvasCopy.wanted(list, hiding: ["NSTP101"], cal: cal, now: now).map(\.id) == ["next", "today"])
        }

        /// A copy that was made twice goes back to one.
        @Test func testACopyIsThereOnce() {
            let (byKey, twice) = CanvasCopy.sorted([(key: "a", copy: 1), (key: "b", copy: 2), (key: "a", copy: 3), (key: "a", copy: 4)])
            #expect(byKey == ["a": 1, "b": 2])
            #expect(twice == [3, 4])
        }

        /// You pick another Google calendar for the copies. Listy's own leave the old one, and nothing else in it does.
        @Test func testCopiesLeaveTheOldGoogleCalendar() async {
            let now = Date(), soon = now.addingTimeInterval(5 * 86_400), over = now.addingTimeInterval(-5 * 86_400)
            func event(_ name: String, _ start: GTime, _ mark: [String: String]? = nil) -> GEvent {
                GEvent(id: name, status: "confirmed", summary: name, description: "Copied from AnimoSpace by Listy.", htmlLink: nil,
                       start: start, end: start, extendedProperties: mark.map { GExtended(priv: $0) })
            }
            let yours = [
                event("Dentist", GTime(dateTime: ISO.string(soon))),
                event("Birthday", GTime(date: DayDate.string(soon, tz))),
                event("From another app", GTime(dateTime: ISO.string(soon)), ["key": "canvas:1"]),
                event("Copy that's over", GTime(dateTime: ISO.string(over)), ["animoSource": "canvas", "animoKey": "canvas:old"])
            ]
            let kept = yours.compactMap(\.summary).sorted()
            let google = PretendGoogle(["old": yours, "new": yours])
            var day = entry("2", .canvas, "Reading log", cal.startOfDay(for: soon))
            day.allDay = true
            let work = [entry("1", .canvas, "Quiz 3", soon), day]
            func copy(_ items: [SourceEntry], to calendar: String, wanted: Bool = true) async -> String? {
                await SyncEngine.mirrorToGoogle(google, calendarID: calendar, items: items, tz: tz, cal: cal, from: now,
                                                to: now.addingTimeInterval(400 * 86_400), wanted: { wanted })
            }
            // Twice, and each copy is there once.
            for _ in 1...2 { #expect(await copy(work, to: "old") == nil) }
            let full = (kept + ["Quiz 3 (due)", "Reading log (due)"]).sorted()
            #expect(await google.names("old") == full)
            #expect(await copy(work, to: "new") == nil)
            // You picked the old one again in the meantime.
            #expect(await copy([], to: "old", wanted: false) == nil)
            #expect(await google.names("old") == full)
            #expect(await copy([], to: "old") == nil)
            #expect(await google.names("old") == kept)
            #expect(await google.names("new") == full, "only the old one")
        }

        /// The same with a calendar on your Mac.
        @Test func testCopiesLeaveTheOldAppleCalendar() {
            let mac = EKEventStore()
            // (Whole seconds, like a deadline.)
            let soon = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 + 5 * 86_400).rounded())
            func event(_ name: String, _ start: Date, _ notes: String?) -> EKEvent {
                let ev = EKEvent(eventStore: mac)
                ev.title = name
                ev.startDate = start
                ev.endDate = start.addingTimeInterval(900)
                ev.notes = notes
                return ev
            }
            let quiz = entry("1", .canvas, "Quiz 3", soon), log = entry("2", .canvas, "Reading log", soon)
            let box = PretendCalendar([
                event("Dentist", soon, nil),
                event("Study for the quiz", soon, "Copied from AnimoSpace by me"),
                event("Copy that's over", soon.addingTimeInterval(-10 * 86_400), CanvasCopy.appleNotes("canvas:old")),
                event(CanvasCopy.title(quiz), soon, CanvasCopy.appleNotes(CanvasCopy.key(quiz))),
                event(CanvasCopy.title(log), soon, CanvasCopy.appleNotes(CanvasCopy.key(log)))
            ])
            let apple = AppleCalendarService()
            func names() -> [String] { box.events.compactMap(\.title) }
            // One that's still due stays, and isn't written again.
            #expect(apple.mirror(items: [quiz], over: box.events, in: nil, of: box) == nil)
            #expect(names() == ["Dentist", "Study for the quiz", "Copy that's over", "Quiz 3 (due)"])
            #expect(apple.mirror(items: [], over: box.events, in: nil, of: box) == nil)
            #expect(names() == ["Dentist", "Study for the quiz", "Copy that's over"])
            #expect(box.saved == 0)
        }

        // MARK: Updates

        /// With no internet, what's shown is as old as it was.
        @Test func testNothingReadIsNoUpdate() {
            #expect(SyncEngine.isUpdate([.canvas: .ok(3), .gmail: .error("No internet")]))
            #expect(!SyncEngine.isUpdate([.canvas: .error("No internet"), .gmail: .error("No internet"), .apple: .off]))
            #expect(SyncEngine.isUpdate([.canvas: .off, .apple: .off]), "only your own tasks")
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
