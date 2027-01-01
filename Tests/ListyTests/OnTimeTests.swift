import Foundation
import Testing
import UserNotifications
@testable import Listy

// Tasks that are put on hold, move to another day, or cross into another time zone: nothing is lost, and nothing comes late.
extension ListyUnitTests {
    @MainActor
    struct OnTimeTests {
        let tz = TimeZone(identifier: "Asia/Manila")!
        var cal: Calendar { calendar(tz) }

        func calendar(_ zone: TimeZone) -> Calendar {
            var c = Calendar(identifier: .gregorian)
            c.timeZone = zone
            return c
        }

        func at(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
            cal.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
        }

        /// Listy in a folder that's thrown away, without sound.
        func withListy(_ body: (SyncEngine, CompletionStore, ConfigStore) throws -> Void) throws {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("listy-ontime-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let before = Storage.demoFolder
            Storage.demoFolder = dir
            defer {
                Storage.demoFolder = before
                try? FileManager.default.removeItem(at: dir)
            }
            var c = Config()
            c.soundEffects = false
            let settings = ConfigStore(demo: true, initial: c)
            defer { Sounds.enabled = true }
            let engine = SyncEngine(config: settings, apple: AppleCalendarService(), demo: true), done = CompletionStore(demo: true)
            engine.completions = done
            try body(engine, done, settings)
        }

        // MARK: On hold

        /// When the notices about this task come up.
        func moments(_ g: DeadlineGroup, _ done: CompletionStore, _ c: Config, now: Date) -> [Date] {
            Reminders.list(groups: [g], completions: done, config: c, cal: cal, tz: tz, now: now)
                .filter { $0.content.userInfo["task"] as? String == g.taskKey }
                .compactMap { ($0.trigger as? UNCalendarNotificationTrigger).flatMap { cal.date(from: $0.dateComponents) } }
                .sorted()
        }

        /// Put off until tomorrow morning, a quiz tomorrow afternoon is still brought up an hour before, also when Listy isn't
        /// opened again until then.
        @Test func testATaskOnHoldIsStillBroughtUp() throws {
            try withListy { _, done, _ in
                var e = SourceEntry(id: "manual:quiz", source: .manual, title: "Quiz", start: at(2027, 3, 10, 15))
                e.kind = "Exam"
                let g = DeadlineGroup(entries: [e]), now = at(2027, 3, 9, 12)
                var c = Config()
                c.reminderLead = .both
                c.examHeadsUpDays = 1
                c.examHeadsUpMinute = 18 * 60
                #expect(moments(g, done, c, now: now) == [at(2027, 3, 9, 15), at(2027, 3, 9, 18), at(2027, 3, 10, 14)])
                done.hold(g, until: at(2027, 3, 10, 7))
                #expect(moments(g, done, c, now: now) == [at(2027, 3, 10, 14)], "nothing before the hold is over")
                done.release(g.taskKey)
                done.void(g)
                #expect(moments(g, done, c, now: now).isEmpty)
            }
        }

        // MARK: An event that moved in your calendar

        func event(_ id: String, _ start: Date, _ title: String = "Accounting exam", repeats: Bool? = false, allDay: Bool = false) -> SourceEntry {
            var e = SourceEntry(id: "apple:\(id):\(Int(start.timeIntervalSince1970))", source: .apple, title: title, start: start)
            e.externalID = id
            e.kind = "Exam"
            e.allDay = allDay
            e.repeats = repeats
            return e
        }

        /// The exam is an hour later, or on another day: your steps, your note and the time you spent on it stay with it.
        @Test func testAnEventThatMovedKeepsWhatYouDid() throws {
            try withListy { engine, done, _ in
                engine.loadDemo(dated: [event("a", at(2027, 3, 10, 9)), event("b", at(2027, 3, 12, 9), "Law exam")])
                let g = try #require(engine.groups.first)
                done.addStep(g, "Chapters 1 to 4")
                done.setNote(g, "Bring a calculator")
                done.logCooked(key: g.taskKey, minutes: 50)
                engine.loadDemo(dated: [event("a", at(2027, 3, 11, 10)), event("b", at(2027, 3, 12, 9), "Law exam")])
                let moved = try #require(engine.groups.first)
                #expect(moved.start == at(2027, 3, 11, 10))
                #expect(done.steps(moved).map(\.text) == ["Chapters 1 to 4"])
                #expect(done.note(moved) == "Bring a calculator")
                #expect(done.cookedMinutes(moved.taskKey) == 50)
                #expect(done.steps(engine.groups[1]).isEmpty, "the other one has nothing to do with it")
            }
        }

        /// It moves while its card is up, while its line is ticked, or with its reminder still showing: each of those had it by
        /// its old time, and still means the same exam.
        @Test func testAnEventThatMovedIsStillFound() throws {
            let old = DeadlineGroup(entries: [event("a", at(2027, 3, 10, 9))])
            let moved = DeadlineGroup(entries: [event("a", at(2027, 3, 11, 10))]), law = DeadlineGroup(entries: [event("b", at(2027, 3, 12, 9), "Law exam")])
            let now = [law, moved]
            #expect(TaskFind.group(old.taskKey, in: now)?.taskKey == moved.taskKey)
            #expect(TaskFind.latest(old, in: now).taskKey == moved.taskKey)
            #expect(TaskFind.known([old, law], in: now).map(\.taskKey) == [moved.taskKey, law.taskKey])
            #expect(Notice.isAbout(old.taskKey, moved), "Done on its reminder is for this one")
            // Another date of one that repeats is another exam, and of two with one name it can't be told which it was.
            let weekly = DeadlineGroup(entries: [event("a", at(2027, 3, 17, 9), repeats: true)])
            #expect(TaskFind.group(old.taskKey, in: [weekly]) == nil)
            let again = DeadlineGroup(entries: [event("a", at(2027, 3, 19, 9))])
            #expect(TaskFind.group(old.taskKey, in: [moved, again]) == nil)
            #expect(TaskFind.group(old.taskKey, in: [law]) == nil, "it was deleted")
        }

        /// An exam moved in the Calendar app: its note on the desktop stays where you put it.
        @Test func testTheNoteOfAnEventThatMovedStaysWhereItWas() throws {
            try withListy { engine, _, _ in
                let places = DeskPlaces.shared, spot = DeskSpot(x: 210, y: 340)
                engine.loadDemo(dated: [event("placed", at(2027, 3, 10, 9))])
                let old = try #require(engine.groups.first).taskKey
                defer { places.forget() }
                places.set("note:" + old, spot)
                engine.loadDemo(dated: [event("placed", at(2027, 3, 11, 10))])
                let new = try #require(engine.groups.first).taskKey
                #expect(new != old)
                #expect(places.spot("note:" + new) == spot)
                #expect(places.spot("note:" + old) == nil)
            }
        }

        /// Of an event that repeats, each date stands by itself: last week's tick isn't this week's.
        @Test func testARepeatingEventsTickStaysOnItsDate() throws {
            try withListy { engine, done, _ in
                for repeats in [true, nil] {
                    engine.loadDemo(dated: [event("lab", at(2027, 3, 3, 9), "Lab exam", repeats: repeats)])
                    done.toggle(engine.groups[0], cal: cal)
                    engine.loadDemo(dated: [event("lab", at(2027, 3, 10, 9), "Lab exam", repeats: repeats)])
                    #expect(!done.isDone(engine.groups[0]))
                    done.undo("apple:lab:\(Int(at(2027, 3, 3, 9).timeIntervalSince1970))")
                }
            }
        }

        /// Whether it repeats is kept with what was read last. A list from before Listy knew still loads, and doesn't say.
        @Test func testWhatWasReadLastSaysWhetherItRepeats() throws {
            let read = SourceCache(dated: [event("a", at(2027, 3, 10)), event("b", at(2027, 3, 10), repeats: true)], saved: at(2027, 3, 9))
            let saved = try JSONEncoder().encode(read.bare)
            #expect(try JSONDecoder().decode(SourceCache.self, from: saved).dated.map(\.repeats) == [false, true])
            let old = String(decoding: saved, as: UTF8.self).replacingOccurrences(of: #""repeats":(true|false),?"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: ",}", with: "}")
            #expect(!old.contains("repeats"))
            #expect(try JSONDecoder().decode(SourceCache.self, from: Data(old.utf8)).dated.map(\.repeats) == [nil, nil])
        }

        // MARK: Your own task that's also in your calendar

        /// You connect your calendar and it has the quiz you'd typed in: one ticket, with what you did on yours. The event goes
        /// away again, and it's all still on yours.
        @Test func testYourTaskKeepsWhatYouDidWhenItsInYourCalendarToo() throws {
            try withListy { engine, done, _ in
                var mine = ManualTask(id: "manual:quiz", due: at(2027, 3, 10, 9)), other = ManualTask(id: "manual:essay", due: at(2027, 3, 10, 9))
                mine.title = "Accounting exam"
                other.title = "Essay"
                engine.loadDemoBoard([mine, other])
                let g = try #require(engine.groups.first { $0.title == mine.title })
                done.addStep(g, "Chapters 1 to 4")
                done.setNote(g, "Bring a calculator")
                done.logCooked(key: g.taskKey, minutes: 50)
                done.toggle(g, cal: cal)
                engine.loadDemo(dated: [event("a", at(2027, 3, 10, 9))])
                let both = try #require(engine.groups.first { $0.entries.count == 2 })
                #expect(both.lead.source == .apple)
                #expect(done.isDone(both))
                #expect(done.steps(both).map(\.text) == ["Chapters 1 to 4"])
                #expect(done.note(both) == "Bring a calculator")
                #expect(done.cookedMinutes(both.taskKey) == 50)
                engine.loadDemo(dated: [])
                #expect(engine.groups.count == 2)
                let again = try #require(engine.groups.first { $0.title == mine.title })
                #expect(done.isDone(again))
                #expect(done.steps(again).map(\.text) == ["Chapters 1 to 4"])
                #expect(engine.groups.filter { done.isDone($0) }.count == 1)
            }
        }

        /// Your other Mac reads its own calendars, and the same event goes by another name there. What you did with a task of
        /// yours stays under the task's own name, so it's there too.
        @Test func testYourTaskIsDoneOnYourOtherMacToo() throws {
            try withListy { engine, done, _ in
                var mine = ManualTask(id: "manual:quiz", due: at(2027, 3, 10, 9))
                mine.title = "Accounting exam"
                engine.loadDemoBoard([mine])
                done.addStep(engine.groups[0], "Chapters 1 to 4")
                done.toggle(engine.groups[0], cal: cal)
                engine.loadDemo(dated: [event("a", at(2027, 3, 10, 9))])
                #expect(engine.groups.map { done.isDone($0) } == [true])
                let there = CompletionStore(demo: true)
                #expect(there.isDone(key: mine.id))
                #expect(there.extras.steps[mine.id]?.count == 1)
            }
        }

        /// A new task just like an event you've done isn't hidden in it, and the event stays done.
        @Test func testANewTaskLikeADoneEventIsATaskOfItsOwn() throws {
            try withListy { engine, done, _ in
                engine.loadDemo(dated: [event("a", at(2027, 3, 10, 9))])
                done.toggle(engine.groups[0], cal: cal)
                var mine = ManualTask(id: "manual:quiz", due: at(2027, 3, 10, 9))
                mine.title = "Accounting exam"
                engine.saveManual(mine)
                #expect(engine.groups.count == 2)
                #expect(engine.groups.filter { done.isDone($0) }.map(\.lead.source) == [.apple])
            }
        }

        /// Steps written on an event go along when you add the same task yourself, also when the event moves just then.
        @Test func testWhatYouDidWithAnEventGoesToYourTask() throws {
            try withListy { engine, done, _ in
                engine.loadDemo(dated: [event("a", at(2027, 3, 9, 9)), event("b", at(2027, 3, 20, 9), "Law exam")])
                for g in engine.groups { done.addStep(g, "Chapters 1 to 4") }
                var mine = ManualTask(id: "manual:quiz", due: at(2027, 3, 10, 9)), law = ManualTask(id: "manual:law", due: at(2027, 3, 20, 9))
                mine.title = "Accounting exam"
                law.title = "Law exam"
                engine.saveManual(law)
                engine.saveManual(mine)
                #expect(engine.groups.map { $0.entries.count } == [1, 1, 2])
                engine.loadDemo(dated: [event("a", at(2027, 3, 10, 9)), event("b", at(2027, 3, 20, 9), "Law exam")])
                #expect(engine.groups.map(\.taskKey) == ["manual:quiz", "manual:law"])
                #expect(engine.groups.map { done.steps($0).count } == [1, 1])
            }
        }

        /// The list of what you finished can't be read just now (it's still coming from iCloud Drive). An event that moved
        /// waits for it, instead of putting an empty list in its place.
        @Test func testNothingIsSavedOverAListThatCantBeRead() throws {
            try withListy { engine, done, _ in
                engine.loadDemo(dated: [event("a", at(2027, 3, 10, 9)), event("q", at(2027, 3, 11, 9), "Law exam")])
                done.addStep(engine.groups[0], "Chapters 1 to 4")
                done.toggle(engine.groups[1], cal: cal)
                let url = Storage.url("completed.json"), whole = try Data(contentsOf: url)
                try whole.prefix(20).write(to: url)
                done.reload()
                engine.loadDemo(dated: [event("a", at(2027, 3, 12, 9)), event("q", at(2027, 3, 11, 9), "Law exam")])
                #expect(try Data(contentsOf: url) == whole.prefix(20))
                // It's here now.
                try whole.write(to: url)
                done.reload()
                engine.regroup()
                #expect(engine.groups.map { done.isDone($0) } == [true, false])
                #expect(engine.groups.map { done.steps($0).count } == [0, 1])
            }
        }

        /// Your task had gone with an event. Take its due date off, and what's on it stays on it. Delete it, and the event has it.
        @Test func testWhatYouDidStaysWithYourTaskWithoutADay() throws {
            try withListy { engine, done, _ in
                var mine = ManualTask(id: "manual:quiz", due: at(2027, 3, 10, 9))
                mine.title = "Accounting exam"
                engine.saveManual(mine)
                engine.loadDemo(dated: [event("a", at(2027, 3, 10, 9))])
                done.addStep(engine.groups[0], "Chapters 1 to 4")
                mine.noDueDate = true
                engine.saveManual(mine)
                #expect(engine.anytime.map { done.steps($0).count } == [1])
                mine.noDueDate = nil
                engine.saveManual(mine)
                #expect(engine.groups.map { done.steps($0).count } == [1])
                engine.deleteManual(id: mine.id)
                #expect(engine.groups.map(\.lead.source) == [.apple])
                #expect(engine.groups.map { done.steps($0).count } == [1])
            }
        }

        /// The event moves to another day: what you did stays with your own task.
        @Test func testWhatYouDidStaysWithYourTaskWhenTheEventLeavesIt() throws {
            try withListy { engine, done, _ in
                var mine = ManualTask(id: "manual:quiz", due: at(2027, 3, 10, 9))
                mine.title = "Accounting exam"
                engine.loadDemoBoard([mine])
                engine.loadDemo(dated: [event("a", at(2027, 3, 10, 9))])
                done.addStep(engine.groups[0], "Chapters 1 to 4")
                engine.loadDemo(dated: [event("a", at(2027, 3, 12, 9))])
                #expect(engine.groups.map { done.steps($0).count } == [1, 0])
            }
        }

        /// You move one date of a repeating event in Listy: what you did with that date goes along.
        @Test func testARepeatingEventMovedHereKeepsWhatYouDid() throws {
            try withListy { engine, done, _ in
                var e = event("a", at(2027, 3, 10, 9), repeats: true)
                e.writable = true
                e.calendarID = "school"
                engine.loadDemo(dated: [e, event("a", at(2027, 3, 17, 9), repeats: true)])
                done.addStep(engine.groups[0], "Chapters 1 to 4")
                var draft = try #require(engine.draft(for: e))
                draft.start = at(2027, 3, 11, 9)
                #expect(draft.called == engine.groups[0].taskKey)
                done.carry([(from: try #require(draft.called), to: AppleCalendarService.entryID("a", draft.start))])
                engine.loadDemo(dated: [event("a", at(2027, 3, 11, 9), repeats: true), event("a", at(2027, 3, 17, 9), repeats: true)])
                #expect(engine.groups.map { done.steps($0).count } == [1, 0])
            }
        }

        // MARK: The same event on your other Mac

        /// An event has two names: the one in its account is the same on every Mac, and the other is only this Mac's.
        func event(_ here: String, shared: String, _ start: Date, repeats: Bool = false) -> SourceEntry {
            AppleCalendarService.named([event(here, start, repeats: repeats)], shared: [shared])[0]
        }

        @Test func testAnEventGoesByOneNameOnAllYourMacs() {
            let ten = at(2027, 3, 10, 9), later = at(2027, 3, 17, 9)
            func names(_ all: [(String, Date, String?)]) -> [String] {
                AppleCalendarService.named(all.map { event($0.0, $0.1) }, shared: all.map(\.2)).map(\.id)
            }
            #expect(names([("here", ten, "uid:1@school.edu")]) == names([("there", ten, "uid:1@school.edu")]))
            #expect(names([("a", ten, "w"), ("a", later, "w")]) == [AppleCalendarService.entryID("w", ten), AppleCalendarService.entryID("w", later)])
            #expect(names([("a", ten, nil), ("b", ten, "")]) == [AppleCalendarService.entryID("a", ten), AppleCalendarService.entryID("b", ten)])
            #expect(names([("a", ten, "w"), ("b", ten, "w")]) == [AppleCalendarService.entryID("a", ten), AppleCalendarService.entryID("b", ten)],
                    "there twice: never one name for two")
            #expect(AppleCalendarService.event(AppleCalendarService.entryID("uid:1@school.edu", ten)) == "uid:1@school.edu")
        }

        @Test func testATickOnAnEventIsThereOnYourOtherMac() throws {
            try withListy { engine, done, settings in
                engine.loadDemo(dated: [event("here", shared: "w", at(2027, 3, 10, 9))])
                done.toggle(engine.groups[0], cal: cal)
                done.setNote(engine.groups[0], "Bring a calculator")
                let there = SyncEngine(config: settings, apple: AppleCalendarService(), demo: true), theirs = CompletionStore(demo: true)
                there.completions = theirs
                there.loadDemo(dated: [event("there", shared: "w", at(2027, 3, 10, 9))])
                #expect(there.groups.map { theirs.isDone($0) } == [true])
                #expect(there.groups.map { theirs.note($0) } == ["Bring a calculator"])
            }
        }

        /// What you did before events went by that name goes along, and nothing you wrote is thrown away for it.
        @Test func testWhatYouDidUnderTheOldNameGoesAlong() throws {
            for repeats in [false, true] {
                try withListy { engine, done, _ in
                    let old = event("here", at(2027, 3, 10, 9), repeats: repeats), now = event("here", shared: "w", at(2027, 3, 10, 9), repeats: repeats)
                    engine.loadDemo(dated: [old])
                    done.addStep(engine.groups[0], "Chapters 1 to 4")
                    done.setNote(engine.groups[0], "Bring a calculator")
                    // (Your other Mac was first.)
                    done.addStep(DeadlineGroup(entries: [now]), "Read the reviewer")
                    done.setNote(DeadlineGroup(entries: [now]), "Room 201")
                    engine.loadDemo(dated: [now])
                    #expect(done.steps(engine.groups[0]).map(\.text) == ["Read the reviewer", "Chapters 1 to 4"])
                    #expect(done.note(engine.groups[0]) == "Room 201\nBring a calculator")
                    #expect(done.extras.steps.count == 1)
                }
            }
        }

        /// The account gives an event its name a little later, or another one.
        @Test func testAnEventThatGetsAnotherNameKeepsWhatYouDid() {
            let ten = at(2027, 3, 10, 9)
            let old = event("here", shared: "w1", ten, repeats: true), new = event("here", shared: "w2", ten, repeats: true)
            let moves = SyncEngine.renamed(from: [old, event("b", ten)], to: [new, event("b", ten), event("c", ten)])
            #expect(moves.map(\.from) == [old.id])
            #expect(moves.map(\.to) == [new.id])
        }

        /// One event in two of your calendars, and in one of them it moved: what you did stays where you did it.
        @Test func testAnEventThatIsThereTwiceIsntMixedUp() throws {
            try withListy { engine, done, _ in
                let one = event("a", shared: "w", at(2027, 3, 10, 9)), two = event("b", shared: "w", at(2027, 3, 12, 9))
                engine.loadDemo(dated: [one, two])
                done.addStep(engine.groups[0], "Chapters 1 to 4")
                engine.regroup()
                #expect(engine.groups.map { done.steps($0).count } == [1, 0])
            }
        }

        // MARK: Another time zone

        /// An all-day exam in your calendar stays on its day, and what you wrote on it stays on it.
        @Test func testAnAllDayExamKeepsItsDayInAnotherTimeZone() throws {
            try withListy { engine, done, settings in
                var exam = event("a", at(2027, 3, 10), repeats: true, allDay: true)
                exam.end = at(2027, 3, 11)
                let quiz = event("q", at(2027, 3, 10, 15), "Law exam")
                engine.loadDemo(dated: [exam, quiz])
                let g = try #require(engine.groups.first { $0.allDay })
                done.addStep(g, "Chapters 1 to 4")
                let york = try #require(TimeZone(identifier: "America/New_York")), there = calendar(york)
                engine.keepAllDay(from: tz, to: york)
                settings.config.timeZoneID = york.identifier
                engine.regroup()
                let now = try #require(engine.groups.first { $0.allDay })
                #expect(now.start == there.date(from: DateComponents(year: 2027, month: 3, day: 10)))
                #expect(now.end == there.date(from: DateComponents(year: 2027, month: 3, day: 11)))
                #expect(now.taskKey == "apple:a:\(Int(now.start.timeIntervalSince1970))", "the same as when it's read again")
                #expect(done.steps(now).map(\.text) == ["Chapters 1 to 4"])
                #expect(engine.groups.first { $0.title == "Law exam" }?.start == at(2027, 3, 10, 15), "one with a time stays at its moment")
            }
        }

        // MARK: Dates you type

        /// February 29 is only there every four years.
        @Test func testTheTwentyNinthOfFebruary() {
            func due(_ text: String, _ now: Date) -> QuickParse { QuickAdd.parse(text, now: now, cal: cal, stations: StationDef.defaults, courses: []) }
            for text in ["Quiz feb 29", "Quiz 29 feb", "Quiz 2/29"] {
                let p = due(text, at(2027, 11, 3, 10))
                #expect(p.due == at(2028, 2, 29, 23, 59), "\(text)")
                #expect(p.title == "Quiz")
            }
            #expect(due("Quiz feb 29", at(2028, 2, 1)).due == at(2028, 2, 29, 23, 59))
            #expect(due("Quiz feb 29", at(2028, 3, 1)).title == "Quiz feb 29", "there's none for years")
            #expect(due("Quiz feb 30", at(2027, 11, 3)).title == "Quiz feb 30")
        }

        /// "Tom" is short for tomorrow, but not when the line says another day.
        @Test func testTomIsAlsoAFriend() {
            func read(_ text: String) -> QuickParse {
                QuickAdd.parse(text, now: at(2027, 1, 6, 13), cal: cal, stations: StationDef.defaults, courses: [])
            }
            for (text, title, day) in [("Call Tom friday", "Call Tom", 8), ("Email Tom about the lab jan 15", "Email Tom about the lab", 15),
                                       ("quiz tom", "Quiz", 7), ("quiz tom 3pm", "Quiz", 7)] {
                let p = read(text)
                #expect(p.title == title)
                #expect(cal.component(.day, from: p.due) == day, "\(text)")
            }
        }

        // MARK: Days that aren't 24 hours

        /// The night the clocks go forward, a day has 23 hours. An all-day task that's over then is over.
        @Test func testANoteGoesOnWhenItsDayIsOver() throws {
            let york = calendar(try #require(TimeZone(identifier: "America/New_York")))
            func day(_ d: Int) throws -> DeadlineGroup {
                var e = SourceEntry(id: "manual:a@\(d)", source: .manual, title: "Log", start: try #require(york.date(from: DateComponents(year: 2027, month: 3, day: d))))
                e.allDay = true
                return DeadlineGroup(entries: [e])
            }
            let night = try #require(york.date(from: DateComponents(year: 2027, month: 3, day: 15, hour: 0, minute: 30)))
            #expect(TaskNotes.next([try day(14), try day(15)], now: night, cal: york)?.id == "manual:a@15")
        }

        /// In Cairo and Havana the clocks change at midnight, so one day a year begins at one. What's for that day is due as it
        /// ends, and not an hour into the next.
        @Test func testADayThatBeginsAtOneEndsAtMidnight() {
            var hours: [Int] = []
            for (zone, y, m, d) in [("Africa/Cairo", 2027, 4, 30), ("America/Havana", 2027, 3, 14)] {
                var there = Calendar(identifier: .gregorian)
                there.timeZone = TimeZone(identifier: zone)!
                let noon = there.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
                let day = there.startOfDay(for: noon), next = there.date(from: DateComponents(year: y, month: m, day: d + 1))!
                hours.append(there.component(.hour, from: day))
                var e = SourceEntry(id: "manual:d", source: .manual, title: "Essay", start: day)
                e.allDay = true
                #expect(DeadlineGroup(entries: [e]).due(cal: there, now: noon) == there.startOfDay(for: next), "\(zone)")
            }
            // (Each macOS has its own list of when clocks change, and not every one has both.)
            #expect(hours.contains(1), "one of them has such a day")
        }

        /// The night the clocks go back, a day has 25 hours, and what you focused in the last one is today's too.
        @Test func testALongDayCountsItsLastHour() throws {
            try withListy { _, done, _ in
                let york = calendar(try #require(TimeZone(identifier: "America/New_York")))
                func at(_ d: Int, _ h: Int) throws -> Date { try #require(york.date(from: DateComponents(year: 2027, month: 11, day: d, hour: h, minute: 30))) }
                for (d, h, m) in [(6, 23, 1), (7, 9, 20), (7, 23, 30), (8, 0, 5)] { done.logCooked(key: nil, minutes: m, at: try at(d, h)) }
                #expect(done.cookedMinutes(on: try at(7, 23), cal: york) == 50)
            }
        }
    }
}
