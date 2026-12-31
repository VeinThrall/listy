import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// Checks of the parts that read your sources, group duplicates, and work out dates and colors.
    /// Nothing here touches the network, your Keychain or your saved tasks. Run with `swift test`.
    @MainActor
    struct AppLogicTests {
        let tz = TimeZone(identifier: "Asia/Manila")!
        var cal: Calendar {
            var c = Calendar(identifier: .gregorian)
            c.timeZone = tz
            return c
        }
        /// Sunday, Dec 13, 2026, 1:05 PM in Manila.
        var now: Date { at(2026, 12, 13, 13, 5) }

        func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
            cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
        }

        func day(_ d: Date) -> String {
            let f = DateFormatter()
            f.calendar = cal
            f.timeZone = tz
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd HH:mm"
            return f.string(from: d)
        }

        func entry(_ id: String, _ source: SourceKind, _ title: String, _ start: Date, course: String? = nil, kind: String = "Assignment") -> SourceEntry {
            var e = SourceEntry(id: id, source: source, title: title, start: start)
            e.course = course
            e.kind = kind
            return e
        }

        // MARK: Grouping duplicates

        @Test func testSameDeadlineFromTwoSourcesIsOneGroup() {
            let a = entry("canvas:1", .canvas, "Business Case Analysis", at(2026, 12, 18, 23, 59), course: "FDNBUSM")
            let b = entry("gmail:1", .gmail, "Business Case Analysis", at(2026, 12, 18, 23, 59), course: "FDNBUSM")
            let g = Grouper.group([b, a], cal: cal)
            #expect(g.count == 1)
            #expect(g[0].lead.source == .canvas, "Canvas leads the group")
            #expect(g[0].sources == [.canvas, .gmail])
        }

        @Test func testDifferentCoursesStaySeparate() {
            let a = entry("canvas:1", .canvas, "Reflection paper", at(2026, 12, 18, 23, 59), course: "FDNECON")
            let b = entry("canvas:2", .canvas, "Reflection paper", at(2026, 12, 18, 23, 59), course: "NSTP101")
            #expect(Grouper.group([a, b], cal: cal).count == 2)
        }

        @Test func testDifferentDaysStaySeparate() {
            let a = entry("canvas:1", .canvas, "Quiz 4", at(2026, 12, 18, 15), course: "FDNACCT", kind: "Quiz")
            let b = entry("canvas:2", .canvas, "Quiz 4", at(2026, 12, 19, 15), course: "FDNACCT", kind: "Quiz")
            #expect(Grouper.group([a, b], cal: cal).count == 2)
        }

        @Test func testSameCanvasLinkGroupsEvenWithDifferentTitles() {
            var a = entry("canvas:1", .canvas, "Unit 4.7.7 Adjustments", at(2026, 12, 9, 13))
            var b = entry("gmail:9", .gmail, "Due date changed", at(2026, 12, 10, 13))
            a.canvasURL = URL(string: "https://dlsu.instructure.com/courses/1/assignments/2")
            b.canvasURL = a.canvasURL
            let g = Grouper.group([a, b], cal: cal)
            #expect(g.count == 1)
            #expect(g[0].conflict != nil, "different dates are flagged")
        }

        // MARK: One task never hides another

        @Test func testQuizzesWithOtherNumbersStaySeparate() {
            let four = entry("canvas:1", .canvas, "Quiz 4: Ratio Analysis", at(2026, 12, 18, 15), course: "FDNACCT", kind: "Quiz")
            func together(_ title: String, _ source: SourceKind = .manual, hour: Int = 15) -> Bool {
                Grouper.group([four, entry("x", source, title, at(2026, 12, 18, hour), course: "FDNACCT", kind: "Quiz")], cal: cal).count == 1
            }
            #expect(!together("Quiz 3"))
            #expect(!together("Quiz No. 3: Ratio Analysis"), "however alike the rest is")
            #expect(!together("FDNACCT long quiz #5", .google))
            #expect(!together("Quiz: Journal entries"), "it says what it's about, and that's something else")
            // The same one, found somewhere else.
            #expect(together("FDNACCT quiz", .google))
            #expect(together("Quiz", .manual, hour: 16))
            #expect(together("Quiz 4"))
            #expect(together("Quiz #04 (Chapters 5-6)", .gmail))
            #expect(together("Ratio analysis quiz", .apple))
        }

        @Test func testWorkWithOtherNumbersStaysSeparate() {
            let ten = entry("canvas:1", .canvas, "Reflection Journal: Week 10", at(2026, 12, 18, 23, 59), course: "FDNECON")
            let nine = entry("gmail:1", .gmail, "Reflection Journal: Week 9", at(2026, 12, 18, 23, 59), course: "FDNECON")
            #expect(Grouper.group([ten, nine], cal: cal).count == 2)
            #expect(Grouper.sameNumber("Problem set 2", "Problem Set 2 (due 11:59 PM)") == true)
            #expect(Grouper.sameNumber("Quizzes 3 & 4", "Quiz 4") == true)
            #expect(Grouper.sameNumber("Quiz 4", "Quiz on Dec 18") == nil, "a date isn't which quiz it is")
            // Only "Quiz", and nothing says of which class.
            let three = entry("canvas:3", .canvas, "Quiz 3", at(2026, 12, 18, 15), course: "FDNACCT", kind: "Quiz")
            func tickets(_ title: String, _ course: String?) -> Int {
                Grouper.group([three, entry("g", .google, title, at(2026, 12, 18, 15), course: course, kind: "Quiz")], cal: cal).count
            }
            #expect(tickets("Quiz", nil) == 2)
            #expect(tickets("Quiz", "FDNACCT") == 1)
            #expect(tickets("Quiz 3", nil) == 1)
            #expect(Grouper.sameNumber("Essay due 11:59 PM", "Essay due 5:00 PM") == nil, "and neither is a time")
            #expect(Grouper.sameNumber("Quiz 4 - 45 points", "Quiz 5") == false)
            #expect(Grouper.numbers("Quiz No. 4 (Chapters 5-7)") == ["quiz": ["4"], "chapter": ["5", "6", "7"]])
        }

        /// Everything AnimoSpace lists is its own task, and so is everything you type in.
        @Test func testTwoTasksFromOnePlaceAreTwoTasks() {
            func two(_ source: SourceKind, _ a: String, _ b: String) -> [DeadlineGroup] {
                Grouper.group([entry("\(source):1", source, a, at(2026, 12, 18, 23, 59), course: "FDNACCT", kind: "Quiz"),
                               entry("\(source):2", source, b, at(2026, 12, 18, 23, 59), course: "FDNACCT", kind: "Quiz")], cal: cal)
            }
            #expect(two(.canvas, "Quiz: Ratios", "Quiz: Ledgers").count == 2)
            #expect(two(.manual, "Quiz", "Quiz").count == 2)
            #expect(two(.gmail, "Quiz: Ratios", "Reminder: Quiz Ratios").count == 1, "two emails about one quiz")
            // An email goes with the one it's about, whichever comes first.
            let mail = entry("gmail:1", .gmail, "Quiz: Ledgers", at(2026, 12, 18, 23, 0), course: "FDNACCT", kind: "Quiz")
            let all = Grouper.group([mail] + two(.canvas, "Quiz: Ratios", "Quiz: Ledgers").flatMap(\.entries), cal: cal)
            #expect(all.count == 2)
            #expect(all.first { $0.entries.contains(mail) }?.title == "Quiz: Ledgers")
        }

        @Test func testOneThatStandsApartIsNeverTakenForAnother() {
            var mine = entry("manual:1", .manual, "Quiz 4", at(2026, 12, 18, 15), course: "FDNACCT", kind: "Quiz")
            let four = entry("canvas:1", .canvas, "Quiz 4", at(2026, 12, 18, 15), course: "FDNACCT", kind: "Quiz")
            #expect(Grouper.group([mine, four], cal: cal).count == 1)
            mine.apart = true
            #expect(Grouper.group([mine, four], cal: cal).count == 2)
        }

        /// Events aren't on any list of things to do, so what you add never goes into one.
        @Test func testAnEventNeverTakesInATask() {
            func event(_ title: String, _ hour: Int, allDay: Bool = false, kind: String = "Event") -> SourceEntry {
                var e = entry("google:1", .google, title, at(2026, 12, 25, hour), kind: kind)
                e.allDay = allDay
                return e
            }
            for (theirs, yours) in [(event("Thesis meeting", 15), "Thesis"), (event("Christmas", 0, allDay: true, kind: "Holiday"), "Buy Christmas gifts")] {
                let all = Grouper.group([theirs, entry("manual:1", .manual, yours, at(2026, 12, 25, 16), kind: "Other")], cal: cal)
                #expect(all.count == 2)
                #expect(all.filter(\.isTask).map(\.title) == [yours])
            }
            // A copy of a school task in your calendar is still that task.
            let both = Grouper.group([entry("canvas:1", .canvas, "Christmas essay", at(2026, 12, 25, 16)), event("Christmas essay", 16)], cal: cal)
            #expect(both.count == 1)
            #expect(both[0].isTask)
            // Your own in a station that you called "Event" is one too.
            #expect(DeadlineGroup(entries: [entry("manual:1", .manual, "Booth", at(2026, 12, 25, 16), kind: "Event")]).isTask)
        }

        /// The same words twice, with no due date: finishing one never finishes the other.
        @Test func testTwoOfYoursWithNoDueDateAreTwo() {
            func undated(_ id: String, _ source: SourceKind) -> SourceEntry {
                var e = entry(id, source, "Buy milk", at(2026, 12, 18))
                e.undated = true
                return e
            }
            #expect(SyncEngine.anytimeGroups([undated("manual:1", .manual), undated("manual:2", .manual)]).count == 2)
            #expect(SyncEngine.anytimeGroups([undated("classroom:1", .classroom), undated("classroom:2", .classroom)]).count == 2)
            #expect(SyncEngine.anytimeGroups([undated("gmail:1", .gmail), undated("gmail:2", .gmail)]).count == 1, "two emails about one thing")
        }

        // MARK: Repeating tasks

        private func repeating(_ rule: RepeatRule, from first: Date, until: Date, now: Date) -> [DeadlineGroup] {
            var t = ManualTask(id: "manual:log", due: first)
            t.title = "Reading log"
            t.repeatRule = rule
            return t.entries(stations: StationDef.defaults, until: until, cal: cal, now: now).map { DeadlineGroup(entries: [$0]) }
        }

        /// Missing one date doesn't hide today's.
        @Test func testAMissedDateDoesntHideTheNextOne() {
            let before = Storage.demoFolder
            Storage.demoFolder = FileManager.default.temporaryDirectory.appendingPathComponent("listy-repeat-\(UUID().uuidString)")
            defer { Storage.demoFolder = before }
            let now = at(2026, 12, 18, 12)
            let days = repeating(.daily, from: at(2026, 12, 16, 20), until: at(2026, 12, 25), now: now)
            let hung = Rail.tickets(groups: days, completions: CompletionStore(demo: true), config: Config(), cal: cal, now: now)
            #expect(hung.map(\.start) == [at(2026, 12, 16, 20), at(2026, 12, 18, 20)], "the one you missed, and tonight's")

            // A school task that took in one of yours stands by itself.
            var school = days[1]
            school.entries.insert(entry("canvas:1", .canvas, "Reading log", at(2026, 12, 17, 20)), at: 0)
            #expect(school.series == nil)
        }

        /// A daily task from long ago: today's is there, and not every day since then.
        @Test func testAnOldRepeatingTaskGoesOn() {
            let now = at(2026, 12, 18, 12)
            let rules: [(RepeatRule, Int)] = [(.daily, 100), (.weekly, 20), (.biweekly, 12), (.monthly, 8)]
            for (rule, most) in rules {
                let first = rule.occurrence(rule == .daily ? -900 : -30, from: at(2026, 12, 18, 20), cal: cal)!
                let days = repeating(rule, from: first, until: at(2027, 1, 20), now: now)
                #expect(days.first?.start == first, "its first date names the task")
                #expect(days.contains { $0.start == at(2026, 12, 18, 20) }, "\(rule)")
                #expect(days.count <= most, "\(rule): \(days.count)")
                #expect(Set(days.map(\.id)).count == days.count)
                // None is skipped on the way: the same as counting from the start.
                let all = (0..<2000).compactMap { rule.occurrence($0, from: first, cal: cal) }.filter { $0 >= at(2026, 11, 1) && $0 <= at(2027, 1, 20) }
                #expect(days.map(\.start).filter { $0 >= at(2026, 11, 1) } == all, "\(rule)")
            }
            let before = Storage.demoFolder
            Storage.demoFolder = FileManager.default.temporaryDirectory.appendingPathComponent("listy-old-\(UUID().uuidString)")
            defer { Storage.demoFolder = before }
            let days = repeating(.daily, from: at(2026, 1, 1, 20), until: at(2026, 12, 25), now: now)
            #expect(Rail.missed(groups: days, completions: CompletionStore(demo: true), cal: cal, now: now).count == 21, "three weeks back")
        }

        // MARK: Your Mac's calendars

        /// A date read in the Mac's time zone, for someone with another one in Listy.
        @Test func testADateMeansYourTimeZone() {
            let la = TimeZone(identifier: "America/Los_Angeles")!
            var there = Calendar(identifier: .gregorian)
            there.timeZone = la
            let noon = there.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 12))!
            #expect(AppleCalendarService.sameClock(noon, from: la, in: tz) == at(2026, 12, 28, 12))
            #expect(AppleCalendarService.sameClock(at(2026, 12, 28, 12), from: tz, in: la) == noon)
        }

        /// A repeating event that has gone isn't its first date.
        @Test func testARepeatingEventIsTheDateYouPicked() {
            #expect(!AppleCalendarService.isTheOne(repeats: true, picked: Date()))
            #expect(AppleCalendarService.isTheOne(repeats: false, picked: Date()))
            #expect(AppleCalendarService.isTheOne(repeats: true, picked: nil))
        }

        // MARK: Alike

        @Test func testSimilarityIgnoresFillerWords() {
            #expect(Grouper.similarity("Reminder: the Reflection Paper", "Reflection paper") == 1.0)
            #expect(Grouper.similarity("", "Reflection") == 0)
        }

        @Test func testGroupsAreSortedByStart() {
            let a = entry("1", .canvas, "Later", at(2026, 12, 20))
            let b = entry("2", .canvas, "Sooner", at(2026, 12, 15))
            #expect(Grouper.group([a, b], cal: cal).map(\.title) == ["Sooner", "Later"])
        }

        // MARK: Tasks and dates

        @Test func testEventsAreNotTasks() {
            #expect(!DeadlineGroup(entries: [entry("1", .google, "Org meeting", now, kind: "Event")]).isTask)
            #expect(!DeadlineGroup(entries: [entry("1", .google, "Rizal Day", now, kind: "Holiday")]).isTask)
            #expect(DeadlineGroup(entries: [entry("1", .canvas, "Essay", now)]).isTask)
        }

        @Test func testAllDayTasksAreDueAtTheEndOfTheirDay() {
            var e = entry("1", .classroom, "Essay", at(2026, 12, 18))
            e.allDay = true
            #expect(day(DeadlineGroup(entries: [e]).due(cal: cal)) == "2026-12-19 00:00")
        }

        @Test func testTaskKeyPrefersTheCanvasLink() {
            var e = entry("gmail:5", .gmail, "Essay", now)
            e.canvasURL = URL(string: "https://dlsu.instructure.com/courses/1/assignments/2")
            #expect(DeadlineGroup(entries: [e]).taskKey == "url:https://dlsu.instructure.com/courses/1/assignments/2")
            #expect(DeadlineGroup(entries: [entry("gmail:6", .gmail, "x", now)]).taskKey == "gmail:6")
        }

        @Test func testMultiDayEventsOccurOnEachDay() {
            var e = entry("1", .google, "Retreat", at(2026, 12, 14), kind: "Event")
            e.allDay = true
            e.end = at(2026, 12, 16)
            let g = DeadlineGroup(entries: [e])
            #expect(g.occurs(on: at(2026, 12, 14), cal: cal))
            #expect(g.occurs(on: at(2026, 12, 15), cal: cal))
            #expect(!g.occurs(on: at(2026, 12, 16), cal: cal), "the end day is exclusive")
        }

        // MARK: Stations

        @Test func testStationsCatchByTypeAndWords() {
            let list = StationDef.defaults
            let exam = DeadlineGroup(entries: [entry("1", .canvas, "Midterm review", now, kind: "Assignment")])
            #expect(Stations.station(for: exam, in: list).id == "exam", "the word midterm sends it to Exam")
            let quiz = DeadlineGroup(entries: [entry("2", .canvas, "Ratio analysis", now, kind: "Quiz")])
            #expect(Stations.station(for: quiz, in: list).id == "quiz")
            let other = DeadlineGroup(entries: [entry("3", .manual, "Buy groceries", now, kind: "Errand")])
            #expect(Stations.station(for: other, in: list).id == "other")
            #expect(Stations.isExam(exam, in: list))
            #expect(!Stations.isExam(quiz, in: list))
        }

        @Test func testStationListAlwaysEndsWithOneCatchAll() {
            var c = Config()
            c.stations = [StationDef(id: "x", name: "", color: 0xFFFFFF)]
            let list = Stations.list(c)
            #expect(list.count == 2)
            #expect(list[0].name == "Untitled")
            #expect(list.last!.catchAll)
        }

        @Test func testColorMathRoundTrips() {
            for hex: UInt32 in [0xFFD9DF, 0xD6E9FF, 0x00703C, 0x3A4750, 0xF29F05] {
                let v = StationColor.hsl(hex)
                let back = StationColor.fromHSL(v.h, v.s, v.l)
                let (r1, g1, b1) = StationColor.rgb(hex)
                let (r2, g2, b2) = StationColor.rgb(back)
                let drift = abs(r1 - r2) + abs(g1 - g2) + abs(b1 - b2)
                #expect(drift < 0.03, Comment(rawValue: String(format: "%06X", hex)))
            }
            #expect(StationColor.ink(0xFBFAF5) != 0xFBFAF5, "light paper gets a deeper ink")
        }

        // MARK: Small helpers

        @Test func testRailSpanText() {
            #expect(Rail.span(hours: 0.2) == "1H")
            #expect(Rail.span(hours: 5) == "5H")
            #expect(Rail.span(hours: 29) == "1D 5H")
            #expect(Rail.span(hours: 72) == "3D")
            #expect(Rail.span(hours: -30) == "1D 6H")
        }

        @Test func testDurationText() {
            #expect(Report.duration(0) == "0m")
            #expect(Report.duration(45) == "45m")
            #expect(Report.duration(60) == "1h")
            #expect(Report.duration(135) == "2h 15m")
        }

        /// The daily report's notice is written ahead, in the morning say, and goes by the time it shows.
        @Test func testTheDailyNoticeGoesByWhenItShows() {
            // (An empty folder, never your own ticks.)
            let before = Storage.demoFolder
            Storage.demoFolder = FileManager.default.temporaryDirectory.appendingPathComponent("listy-notice-\(UUID().uuidString)")
            defer { Storage.demoFolder = before }
            let done = CompletionStore(demo: true)
            let groups = Grouper.group([
                entry("canvas:1", .canvas, "Afternoon quiz", at(2026, 12, 18, 17, 0)),
                entry("canvas:2", .canvas, "Essay", at(2026, 12, 18, 23, 59)),
                entry("canvas:3", .canvas, "Reading", at(2026, 12, 19, 9, 0))
            ], cal: cal)
            func words(_ shows: Date, incomplete: Bool = false) -> String {
                Reminders.dailyWords(groups: groups, completions: done, cal: cal, now: at(2026, 12, 18, 8, 0), shows: shows, incomplete: incomplete)
            }
            let evening = words(at(2026, 12, 18, 21, 0))
            #expect(evening.contains("1 still due later today, and 1 slipped past its time."), "\(evening)")
            #expect(evening.hasSuffix("Tomorrow: Reading."))
            #expect(words(at(2026, 12, 18, 12, 0)).contains("2 still due later today."), "at noon neither has slipped")
            #expect(words(at(2026, 12, 18, 21, 0), incomplete: true).contains("something may be missing"))
            #expect(!words(at(2026, 12, 19, 21, 0)).contains("slipped"), "tomorrow's says nothing yet")
        }

        @Test func testMetaLineSkipsMissingParts() {
            #expect(metaLine("FDNACCT", nil, "Due Dec 18") == "FDNACCT · Due Dec 18")
            #expect(metaLine(nil, "") == "")
        }

        @Test func testOnlyHttpsLinksOpen() {
            #expect(safeLink(URL(string: "https://dlsu.instructure.com")) != nil)
            #expect(safeLink(URL(string: "http://example.com")) == nil)
            #expect(safeLink(URL(string: "file:///etc/passwd")) == nil)
            #expect(safeLink(nil) == nil)
        }

        @Test func testBase64URLRoundTrip() {
            let d = Data([0xfb, 0xff, 0x3e, 0x00, 0x10])
            #expect(!(d.base64URL.contains("+") || d.base64URL.contains("/") || d.base64URL.contains("=")))
            #expect(Data(base64URL: d.base64URL) == d)
        }

        // MARK: Settings and reminders

        @Test func testOldSettingsStillLoad() throws {
            let old = #"{"timeZoneID":"Asia/Manila","appleEnabled":true}"#.data(using: .utf8)!
            let c = try JSONDecoder().decode(Config.self, from: old)
            #expect(c.appleEnabled)
            #expect(c.cookMinutes == 50, "settings added later fall back to their defaults")
            #expect(c.stations.count == StationDef.defaults.count)
            let again = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(c))
            #expect(again == c)
        }

        @Test func testReminderOffsets() {
            #expect(ReminderLead.off.offsets == [])
            #expect(ReminderLead.both.offsets == [86_400, 3600])
        }

        @Test func testOverviewWindows() {
            var c = Config()
            c.overviewRange = .week
            let w = Overview.window(c, cal: cal, now: now)
            #expect(w.duration == 7 * 86_400)
            #expect(w.contains(now))
            c.overviewRange = .term
            c.termStart = at(2026, 9, 1)
            c.termEnd = at(2026, 12, 19)
            let t = Overview.window(c, cal: cal, now: now)
            #expect(day(t.start) == "2026-09-01 00:00")
            #expect(day(t.end) == "2026-12-20 00:00", "the last day of term counts")
        }

        @Test func testRepeatRulesStepCorrectly() {
            let start = at(2026, 12, 18, 23, 59)
            #expect(day(RepeatRule.daily.occurrence(3, from: start, cal: cal)!) == "2026-12-21 23:59")
            #expect(day(RepeatRule.weekly.occurrence(2, from: start, cal: cal)!) == "2027-01-01 23:59")
            #expect(day(RepeatRule.biweekly.occurrence(1, from: start, cal: cal)!) == "2027-01-01 23:59")
        }

        @Test func testQuickAddPieces() {
            #expect(QuickAdd.ordinal("18th") == 18)
            #expect(QuickAdd.ordinal("181") == nil)
            #expect(QuickAdd.timeOf("3:30pm", next: nil)?.minutes == 15 * 60 + 30)
            #expect(QuickAdd.timeOf("12am", next: nil)?.minutes == 0)
            #expect(QuickAdd.timeOf("9", next: "pm")?.words == 2)
            #expect(QuickAdd.timeOf("pizza", next: nil) == nil)
            #expect(QuickAdd.isCourseLike("NSTP101"))
            #expect(QuickAdd.isCourseLike("FDNACCT"))
            #expect(!QuickAdd.isCourseLike("LAB"))
            #expect(!QuickAdd.isCourseLike("Essay"))
        }

        @MainActor
        @Test func testTimerClock() {
            #expect(CookTimer.clock(50 * 60) == "50:00")
            #expect(CookTimer.clock(3725) == "1:02:05")
            #expect(CookTimer.clock(0) == "00:00")
        }

        @Test func testWidgetSnapshotRoundTrip() throws {
            let enc = JSONEncoder()
            enc.dateEncodingStrategy = .iso8601
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .iso8601
            let s = WidgetSnapshot.sample
            let back = try dec.decode(WidgetSnapshot.self, from: enc.encode(s))
            #expect(back.upcoming.map(\.id) == s.upcoming.map(\.id))
            #expect(back.total == 8)
        }
    }
}
