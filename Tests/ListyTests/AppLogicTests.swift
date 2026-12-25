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

        // MARK: Course codes

        @Test func testCourseCodeFromCanvas() {
            #expect(CourseCode.fromCanvas("[1261_FDNBUSM_C08B] - BUSINESS MATHEMATICS AND FINANCE") == "FDNBUSM")
            #expect(CourseCode.fromCanvas("1261_NSTP101_C08B") == "NSTP101")
            #expect(CourseCode.fromCanvas("Business Mathematics") == nil)
            #expect(CourseCode.fromCanvas(nil) == nil)
        }

        @Test func testCourseCodeGuess() {
            #expect(CourseCode.guess("FDNACCT C08B - Accounting") == "FDNACCT")
            #expect(CourseCode.guess("") == nil)
            #expect(CourseCode.guess("art club") == "art club")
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

        // MARK: AnimoSpace's calendar link

        /// The calendar feed doesn't say what's turned in. What was known stays.
        @Test func testTurnedInWorkStaysTurnedIn() {
            func merged(_ feed: [SourceEntry], _ last: [SourceEntry]?) -> [SourceEntry] {
                CanvasFeed.merged(feed, with: last, since: at(2026, 9, 1), tz: tz, now: at(2026, 12, 20))
            }
            var essay = entry("canvas:assignment:1", .canvas, "Essay", at(2026, 12, 21, 23, 59), course: "FDNECON")
            essay.canvasURL = URL(string: "https://dlsu.instructure.com/courses/1/assignments/1")
            essay.done = true
            var quiz = entry("canvas:quiz:2", .canvas, "Quiz 2", at(2026, 12, 22, 15), course: "FDNACCT", kind: "Quiz")
            quiz.done = true
            var fromFeed = entry("canvas:ics:a1", .canvas, "Essay (new name)", essay.start, course: "FDNECON")
            fromFeed.canvasURL = essay.canvasURL
            let quizFeed = entry("canvas:ics:q2", .canvas, "Quiz 2", quiz.start, course: "FDNACCT", kind: "Quiz")
            let other = entry("canvas:ics:q3", .canvas, "Quiz 3", quiz.start, course: "FDNACCT", kind: "Quiz")
            let read = merged([fromFeed, quizFeed, other], [essay, quiz])
            #expect(read.map(\.done) == [true, true, false])
            essay.note = "Excused"
            #expect(merged([fromFeed, quizFeed], [essay, quiz]).map(\.note) == ["Excused", "Submitted"])
            #expect(merged([other], nil) == [other])
            // Two with one name, due together: only the one you turned in is done, whatever its link looks like once it's graded.
            var first = entry("canvas:ics:a3", .canvas, "Reflection", essay.start, course: "FDNECON"), second = entry("canvas:ics:a4", .canvas, "Reflection", essay.start, course: "FDNECON")
            first.canvasURL = essay.canvasURL
            second.canvasURL = URL(string: "https://dlsu.instructure.com/courses/1/assignments/12")
            var graded = entry("canvas:assignment:1", .canvas, "Reflection", essay.start, course: "FDNECON")
            graded.canvasURL = URL(string: "https://dlsu.instructure.com/courses/1/assignments/1/submissions/7")
            graded.done = true
            #expect(merged([second, first], [graded]).map(\.done) == [false, true])
            // A quiz has another link in the feed than on its own page.
            var online = quiz, inFeed = quizFeed
            online.canvasURL = URL(string: "https://dlsu.instructure.com/courses/1/quizzes/2")
            inFeed.canvasURL = URL(string: "https://dlsu.instructure.com/courses/1/assignments/9")
            #expect(merged([inFeed], [online]).map(\.done) == [true])
        }

        /// A quiz has one page in the link and another on its own. Your ticks, notes and steps are kept by its page, so it keeps
        /// the one it had, and that stays so.
        @Test func testATaskKeepsItsPage() {
            var quiz = entry("canvas:quiz:2", .canvas, "Quiz 2", at(2026, 12, 22, 15), course: "FDNACCT", kind: "Quiz")
            quiz.canvasURL = URL(string: "https://dlsu.instructure.com/courses/1/quizzes/2")
            var inFeed = entry("canvas:ics:event-assignment-9", .canvas, "Quiz 2", quiz.start, course: "1261_FDNACCT")
            inFeed.canvasURL = URL(string: "https://dlsu.instructure.com/courses/1/assignments/9")
            func merged(_ last: [SourceEntry]) -> [SourceEntry] {
                CanvasFeed.merged([inFeed], with: last, since: at(2026, 9, 1), tz: tz, now: at(2026, 12, 20))
            }
            #expect(merged([quiz]).map(\.canvasURL) == [inFeed.canvasURL], "another course's, as far as anyone can tell")
            inFeed.course = "FDNACCT"
            let first = merged([quiz])
            #expect(first.map(\.canvasURL) == [quiz.canvasURL])
            #expect(first.map(\.kind) == ["Quiz"])
            #expect(DeadlineGroup(entries: first).taskKey == DeadlineGroup(entries: [quiz]).taskKey)
            // The teacher moves it to another day: it's still the same one.
            inFeed.start = at(2026, 12, 23, 15)
            let moved = merged(first)
            #expect(moved.map(\.canvasURL) == [quiz.canvasURL])
            #expect(moved.map(\.start) == [inFeed.start])
        }

        /// 11:59 PM is a whole day in the link. A quiz you turned in is still found, and never the other one that day.
        @Test func testDueAtMidnightIsTheSameTask() {
            var quiz = entry("canvas:quiz:2", .canvas, "Quiz 2", at(2026, 12, 22, 23, 59), course: "FDNACCT", kind: "Quiz")
            quiz.done = true
            var inFeed = entry("canvas:ics:a9", .canvas, "Quiz 2", at(2026, 12, 22), course: "FDNACCT")
            inFeed.allDay = true
            func done(_ feed: [SourceEntry], _ last: [SourceEntry]) -> [Bool] {
                CanvasFeed.merged(feed, with: last, since: at(2026, 9, 1), tz: tz, now: at(2026, 12, 20)).map(\.done)
            }
            #expect(done([inFeed], [quiz]) == [true])
            let morning = entry("canvas:ics:a8", .canvas, "Quiz 2", at(2026, 12, 22, 9), course: "FDNACCT")
            #expect(done([morning], [quiz]) == [false], "another time that day")
            var other = inFeed
            other.start = at(2026, 12, 23)
            #expect(done([other], [quiz]) == [false], "another day")
        }

        @Test func testWhatTheFeedCallsItsItems() {
            func event(_ uid: String, _ title: String, _ start: String, _ end: String? = nil) -> String {
                "BEGIN:VEVENT\nUID:\(uid)\nDTSTART;VALUE=DATE:\(start)\n" + (end.map { "DTEND;VALUE=DATE:\($0)\n" } ?? "") + "SUMMARY:\(title)\nEND:VEVENT\n"
            }
            let text = "BEGIN:VCALENDAR\n" + event("a", "Essay", "20261218") + event("", "Talk", "20261219") + event("", "Walk", "20261220")
                + event("b", "Class", "20261221") + event("b", "Class", "20261222") + event("c", "Break", "20261120", "20270106")
                + event("d", "Worked example", "20261223") + event("e", "Final exam", "20261224") + "END:VCALENDAR\n"
            let e = CanvasFeed.entries(text, tz: tz, from: at(2026, 12, 1), to: at(2027, 1, 31))
            #expect(Set(e.map(\.id)).count == 8, "each is its own, and the break that's still on is there")
            #expect(e.first?.id == "canvas:ics:a", "no date, so it can move")
            #expect(e.filter { $0.kind == "Exam" }.map(\.title) == ["Final exam"])
        }

        /// The link goes 30 days back. What's older stays in the term's counts; what the teacher took away goes.
        @Test func testWorkFromBeforeTheLinksReachStays() {
            let now = at(2026, 12, 20)
            let october = entry("canvas:1", .canvas, "Essay", at(2026, 10, 5)), lastYear = entry("canvas:2", .canvas, "Essay", at(2025, 10, 5))
            let gone = entry("canvas:3", .canvas, "Cancelled quiz", at(2026, 12, 15)), next = entry("canvas:ics:4", .canvas, "Paper", at(2026, 12, 22))
            #expect(CanvasFeed.merged([next], with: [october, lastYear, gone], since: at(2026, 9, 1), tz: tz, now: now).map(\.id) == ["canvas:ics:4", "canvas:1"])
        }

        /// A web page isn't an empty calendar, and a reminder's words aren't the event's.
        @Test func testOnlyACalendarIsACalendar() throws {
            #expect(throws: (any Error).self) { try ICS.calendar("<!doctype html><title>Log in</title>") }
            let feed = """
            BEGIN:VCALENDAR
            BEGIN:VEVENT
            UID:1
            SUMMARY:Essay
            DESCRIPTION:Two pages
            DTSTART:20261218T120000Z
            BEGIN:VALARM
            DESCRIPTION:Reminder
            SUMMARY:Alarm
            END:VALARM
            END:VEVENT
            END:VCALENDAR
            """
            let found = ICS.parse(try ICS.calendar(feed), defaultTZ: tz)
            #expect(found.map(\.summary) == ["Essay"])
            #expect(found.first?.description == "Two pages")
        }

        /// A reminder that's never closed doesn't take its event along.
        @Test func testAnAlarmWithoutAnEnd() {
            let feed = """
            BEGIN:VCALENDAR
            BEGIN:VEVENT
            SUMMARY:Essay
            DTSTART:20261218T150000Z
            BEGIN:VALARM
            DESCRIPTION:Reminder
            END:VEVENT
            BEGIN:VEVENT
            SUMMARY:Quiz
            DTSTART:20261219T150000Z
            END:VEVENT
            END:VCALENDAR
            """
            #expect(ICS.parse(feed, defaultTZ: tz).map(\.summary) == ["Essay", "Quiz"])
        }

        /// A class that hides its classwork is left out. No internet, or too many requests, is never "nothing due".
        @Test func testWhatClassroomHides() {
            #expect(ClassroomClient.isHidden(HTTPError(status: 403, body: "")))
            #expect(ClassroomClient.isHidden(HTTPError(status: 404, body: "")))
            #expect(!ClassroomClient.isHidden(HTTPError(status: 429, body: "")))
            #expect(!ClassroomClient.isHidden(HTTPError(status: 503, body: "")))
            #expect(!ClassroomClient.isHidden(URLError(.notConnectedToInternet)))
        }

        // MARK: Dates in emails

        @Test func testDatesInEmails() {
            func found(_ subject: String, _ body: String = "", sent: Date? = nil) -> FoundDate? {
                GmailParser.detectDate(subject: subject, body: body, sent: sent ?? at(2026, 12, 16, 10), tz: tz)
            }
            // The hour it says is the hour where you are, wherever the Mac is.
            #expect(found("Exam on December 28, 2026 at 9:00 AM") == FoundDate(date: at(2026, 12, 28, 9), allDay: false))
            #expect(found("Exam on December 28, 2026") == FoundDate(date: at(2026, 12, 28), allDay: true))
            // Without a year it's the next one.
            #expect(GmailParser.nextYear(at(2030, 1, 8, 17), sent: at(2026, 12, 16), cal: cal) == at(2027, 1, 8, 17))
            #expect(GmailParser.nextYear(at(2030, 12, 16, 9), sent: at(2026, 12, 16, 10), cal: cal) == at(2026, 12, 16, 9))
            #expect(found("Essay due January 8 at 5:00 PM")?.date == at(2027, 1, 8, 17))
            // (macOS takes "due January 8" for the time from now until then.)
            for said in ["due January 8, 2027 at 5:00 PM", "due on January 8 at 5:00 PM", "due by January 8 at 5:00 PM",
                         "open until January 8 at 5:00 PM", "Submit before January 8 at 5:00 PM", "Submit by January 8 at 5:00 PM",
                         "Deadline: January 8 at 5:00 PM"] {
                #expect(found("Essay", said) == FoundDate(date: at(2027, 1, 8, 17), allDay: false), "\(said)")
            }
            #expect(found("Essay due January 8") == FoundDate(date: at(2027, 1, 8), allDay: true))
            #expect(found("Essay until January 8, 2027") == FoundDate(date: at(2027, 1, 8), allDay: true))
            // From one hour to another it's when it starts.
            #expect(found("Exam on January 8 from 2:00 PM to 3:00 PM")?.date == at(2027, 1, 8, 14))
            // Counted from today they'd be another day at every sync.
            #expect(found("Quiz Friday 5:00 PM") == nil)
            #expect(found("Submit until 5:00 PM") == nil)
            let old = Date().addingTimeInterval(-13 * 86_400)
            let next = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: old))!
            #expect(found("Quiz tomorrow at 9:00 AM", sent: old)?.date == cal.date(bySettingHour: 9, minute: 0, second: 0, of: next))
            // When another email was sent is no deadline.
            #expect(found("Quiz coverage", "Noted po\n\nOn Wed, Dec 16, 2026 at 9:12 AM Maria Santos <\nmaria@example.com> wrote:\n> hi") == nil)
            #expect(found("Quiz coverage", "Deadline: December 28, 2026\nOn Wed, Dec 16, 2026 at 9:12 AM Maria wrote:\n> hi")?.date == at(2026, 12, 28))
            #expect(found("Fwd: Quiz", "From: Maria\nDate: Wed, Dec 16, 2026 at 9:12 AM\nSubject: Quiz\n\nSee you") == nil)
            #expect(found("Org night", "Date: January 8, 2027\nVenue: Gym")?.date == at(2027, 1, 8))
        }

        /// A deadline that's over is late, and not gone: macOS doesn't see "due December 1" any more once that's past.
        @Test func testDeadlinesThatAreOver() {
            let sent = at(2025, 11, 20, 10)
            for said in ["The essay is due December 1, 2025 at 5:00 PM.", "due on December 1, 2025 at 5:00 PM", "Submit by December 1, 2025 at 5:00 PM",
                         "Due by December 1, 2025 at 5:00 PM", "Open until December 1, 2025 at 5:00 PM", "Submit before December 1, 2025 at 5:00 PM",
                         "No later than December 1, 2025 at 5:00 PM", "Deadline: December 1, 2025 at 5:00 PM"] {
                let found = GmailParser.detectDate(subject: "Essay", body: said, sent: sent, tz: tz)
                #expect(found == FoundDate(date: at(2025, 12, 1, 17), allDay: false), "\(said)")
            }
            #expect(GmailParser.detectDate(subject: "Essay due December 1", body: "", sent: sent, tz: tz) == FoundDate(date: at(2025, 12, 1), allDay: true))
            #expect(GmailParser.detectDate(subject: "Submit until 5:00 PM", body: "", sent: sent, tz: tz) == nil)
        }

        /// A date read in the Mac's time zone, for someone with another one in Listy.
        @Test func testADateMeansYourTimeZone() {
            let la = TimeZone(identifier: "America/Los_Angeles")!
            var there = Calendar(identifier: .gregorian)
            there.timeZone = la
            let noon = there.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 12))!
            #expect(AppleCalendarService.sameClock(noon, from: la, in: tz) == at(2026, 12, 28, 12))
            #expect(AppleCalendarService.sameClock(at(2026, 12, 28, 12), from: tz, in: la) == noon)
        }

        /// Nothing that someone sends can keep Listy busy for minutes.
        @Test func testEndlessEmailsAreReadQuickly() {
            func mail(_ subject: String, _ html: String) -> GmailMessage? {
                let part: [String: Any] = ["mimeType": "text/html", "headers": [["name": "Subject", "value": subject]],
                                           "body": ["data": Data(html.utf8).base64EncodedString()]]
                let json: [String: Any] = ["id": "1", "threadId": "1", "payload": part]
                return (try? JSONSerialization.data(withJSONObject: json)).flatMap { try? JSONDecoder().decode(GmailMessage.self, from: $0) }
            }
            let start = Date()
            for m in [mail("Quiz", String(repeating: "<", count: 300_000)), mail("Quiz" + String(repeating: " ", count: 20_000) + "x", "hi")] {
                #expect(m != nil)
                if let m { _ = GmailParser.parse(m, account: nil, from: .distantPast, to: .distantFuture, tz: tz) }
            }
            #expect(Date().timeIntervalSince(start) < 5)
        }

        /// A repeating event that has gone isn't its first date.
        @Test func testARepeatingEventIsTheDateYouPicked() {
            #expect(!AppleCalendarService.isTheOne(repeats: true, picked: Date()))
            #expect(AppleCalendarService.isTheOne(repeats: false, picked: Date()))
            #expect(AppleCalendarService.isTheOne(repeats: true, picked: nil))
        }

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

        // MARK: Canvas calendar feed

        let feed = """
        BEGIN:VCALENDAR\r
        BEGIN:VEVENT\r
        UID:event-assignment-2720805\r
        DTSTART:20261218T155900Z\r
        SUMMARY:Business Case Analysis [1261_FDNBUSM_C08B]\r
        URL:https://dlsu.instructure.com/calendar?include_contexts=course_267912&month=12#assignment_2720805\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        UID:event-calendar-event-99\r
        DTSTART;VALUE=DATE:20261221\r
        SUMMARY:Final exam\\, room 401 [1261_FDNACCT_C08B]\r
        DESCRIPTION:Bring a calculator\\nand two pens\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        UID:event-assignment-3\r
        DTSTART;TZID=Asia/Manila:20261216T090000\r
        SUMMARY:Discussion: Data priva\r
         cy [1261_NSTP101_C08B]\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        UID:event-assignment-old\r
        DTSTART:20250101T000000Z\r
        SUMMARY:Last year [1261_FDNACCT_C08B]\r
        END:VEVENT\r
        END:VCALENDAR\r
        """

        @Test func testICSParsing() {
            let evs = ICS.parse(feed, defaultTZ: tz)
            #expect(evs.count == 4)
            #expect(day(evs[0].start!) == "2026-12-18 23:59", "UTC turned into Manila time")
            #expect(evs[1].allDay)
            #expect(evs[1].summary == "Final exam, room 401 [1261_FDNACCT_C08B]", "escaped comma")
            #expect(evs[1].description == "Bring a calculator\nand two pens")
            #expect(evs[2].summary == "Discussion: Data privacy [1261_NSTP101_C08B]", "folded line joined")
            #expect(day(evs[2].start!) == "2026-12-16 09:00")
        }

        @Test func testCanvasFeedEntries() {
            let e = CanvasFeed.entries(feed, tz: tz, from: at(2026, 12, 1), to: at(2027, 1, 31))
            #expect(e.count == 3, "last year's item is outside the window")
            #expect(e[0].title == "Business Case Analysis")
            #expect(e[0].course == "FDNBUSM")
            #expect(e[0].kind == "Assignment")
            #expect(e[0].canvasURL?.absoluteString == "https://dlsu.instructure.com/courses/267912/assignments/2720805")
            #expect(e[1].kind == "Exam")
            #expect(e[1].note == "Bring a calculator\nand two pens", "Exam Prep looks in it for what's covered")
            #expect(e[2].kind == "Discussion")
        }

        // MARK: Gmail

        @Test func testGmailTitleCleanup() {
            #expect(GmailParser.cleanTitle("Assignment Created - Business Case Analysis , [1261_FDNBUSM_C08B] - BUSINESS MATHEMATICS") == "Business Case Analysis")
            #expect(GmailParser.cleanTitle("Re: Fwd: Org fee") == "Org fee")
            #expect(GmailParser.cleanTitle("[DEADLINE] Last Day!!") == "[DEADLINE] Last Day!!")
        }

        @Test func testGmailCanvasDueDates() {
            let sent = at(2026, 12, 5, 10)
            let a = GmailParser.canvasDue(in: "has changed to:\n\n  Dec 9 at 1pm\n\nClick here", sent: sent, tz: tz)
            #expect(day(a!.date) == "2026-12-09 13:00")
            #expect(!a!.allDay)
            let b = GmailParser.canvasDue(in: "due: Dec 10 at 11:59pm", sent: sent, tz: tz)
            #expect(day(b!.date) == "2026-12-10 23:59")
            let c = GmailParser.canvasDue(in: "due: Jan 6", sent: sent, tz: tz)
            #expect(day(c!.date) == "2027-01-06 00:00", "a January date in December means next year")
            #expect(c!.allDay)
            #expect(GmailParser.canvasDue(in: "no dates here", sent: sent, tz: tz) == nil)
        }

        @Test func testGmailKindsAndLinks() {
            #expect(GmailParser.kind(for: "FINAL EXAM schedule", fallback: "Deadline") == "Exam")
            #expect(GmailParser.kind(for: "Quiz Reminder: 4", fallback: "Deadline") == "Quiz")
            #expect(GmailParser.kind(for: "Org fee", fallback: "Deadline") == "Deadline")
            #expect(GmailParser.canvasLink(in: "Click: https://dlsu.instructure.com/courses/268067/assignments/2599306\n")?.absoluteString == "https://dlsu.instructure.com/courses/268067/assignments/2599306")
            #expect(GmailParser.displayName("\"Registrar\" <registrar@dlsu.edu.ph>") == "Registrar")
        }

        // MARK: Classroom

        @Test func testClassroomDueDates() {
            let timed = ClassroomClient.dueDate(ClassroomClient.DateParts(year: 2026, month: 12, day: 18), ClassroomClient.TimeParts(hours: 15, minutes: 59), tz: tz)
            #expect(day(timed!.date) == "2026-12-18 23:59", "Classroom times are UTC")
            let allDay = ClassroomClient.dueDate(ClassroomClient.DateParts(year: 2026, month: 12, day: 18), nil, tz: tz)
            #expect(allDay!.allDay)
            #expect(day(allDay!.date) == "2026-12-18 00:00")
            #expect(ClassroomClient.dueDate(ClassroomClient.DateParts(year: nil, month: 12, day: 18), nil, tz: tz) == nil)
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

        @Test func testPKCEMatchesTheStandardExample() {
            // RFC 7636, appendix B.
            #expect(PKCE.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
            #expect(PKCE.verifier().count >= 43)
        }

        @Test func testBase64URLRoundTrip() {
            let d = Data([0xfb, 0xff, 0x3e, 0x00, 0x10])
            #expect(!(d.base64URL.contains("+") || d.base64URL.contains("/") || d.base64URL.contains("=")))
            #expect(Data(base64URL: d.base64URL) == d)
        }

        @Test func testFormEncoding() {
            #expect(FormEncoding.encode(["a": "x y&z"]) == "a=x%20y%26z")
        }

        // MARK: Settings and reminders

        @Test func testOldSettingsStillLoad() throws {
            let old = #"{"timeZoneID":"Asia/Manila","canvasEnabled":true}"#.data(using: .utf8)!
            let c = try JSONDecoder().decode(Config.self, from: old)
            #expect(c.canvasEnabled)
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
