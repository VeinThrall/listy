import Foundation
import Testing
@testable import Listy

extension ListyUnitTests {
    /// What words mean: the line you type a task on, titles, emails and calendar files. "Now" is Sunday, Dec 13, 2026, 1:05 PM
    /// in Manila.
    @MainActor
    struct WordsTests {
        let tz = TimeZone(identifier: "Asia/Manila")!
        var cal: Calendar {
            var c = Calendar(identifier: .gregorian)
            c.timeZone = tz
            return c
        }

        func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
            cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
        }

        var now: Date { at(2026, 12, 13, 13, 5) }

        func parse(_ s: String, courses: [String] = ["FDNACCT", "NSTP101"]) -> QuickParse {
            QuickAdd.parse(s, now: now, cal: cal, stations: StationDef.defaults, courses: courses)
        }

        // MARK: The line you type a task on

        @Test func testANumberStaysWithWhatItCounts() {
            let quiz = parse("Quiz 3 jan 15"), lab = parse("Lab 2 dec 20")
            #expect(quiz.title == "Quiz 3")
            #expect(quiz.due == at(2027, 1, 15, 23, 59))
            #expect(lab.title == "Lab 2")
            #expect(lab.due == at(2026, 12, 20, 23, 59))
            // Said the other way around, the number is the day.
            #expect(parse("Essay on 3 jan").due == at(2027, 1, 3, 23, 59))
            #expect(parse("Essay 3 jan 5pm").due == at(2027, 1, 3, 17))
        }

        @Test func testAYearAfterTheDateIsItsYear() {
            let p = parse("Thesis jan 5 2028")
            #expect(p.title == "Thesis")
            #expect(p.due == at(2028, 1, 5, 23, 59))
            #expect(parse("Thesis 5 jan 2028 3pm").due == at(2028, 1, 5, 15))
        }

        /// Sunday at 9 AM is over on Sunday at 1 PM.
        @Test func testTodaysNameWithATimeThatsPastIsNextWeek() {
            #expect(parse("Run sunday 9am").due == at(2026, 12, 20, 9))
            #expect(parse("Run sunday 5pm").due == at(2026, 12, 13, 17))
            let gym = parse("Gym every sunday 9am")
            #expect(gym.due == at(2026, 12, 20, 9))
            #expect(gym.repeatRule == .weekly)
        }

        @Test func testEveryOtherMonday() {
            let p = parse("Org meeting every other monday 5pm")
            #expect(p.title == "Org meeting")
            #expect(p.repeatRule == .biweekly)
            #expect(p.due == at(2026, 12, 14, 17))
        }

        @Test func testADayInTheTitleStaysThere() {
            let p = parse("Review monday lecture by friday")
            #expect(p.title == "Review monday lecture")
            #expect(p.due == at(2026, 12, 18, 23, 59))
        }

        /// Next week starts next Monday, whichever way it's said.
        @Test func testADayNextWeek() {
            for line in ["Essay fri next week", "Essay next week fri"] {
                #expect(parse(line).due == at(2026, 12, 18, 23, 59), "\(line)")
                #expect(parse(line).title == "Essay", "\(line)")
            }
            let friday = QuickAdd.parse("Essay fri next week", now: at(2026, 12, 16, 9), cal: cal, stations: StationDef.defaults, courses: [])
            #expect(friday.due == at(2026, 12, 25, 23, 59), "not this week's")
        }

        @Test func testADateSaysMoreThanADay() {
            #expect(parse("Essay fri jan 15").due == at(2027, 1, 15, 23, 59))
            #expect(parse("Essay fri jan 15").title == "Essay")
        }

        @Test func testSmallWordsBeforeTheDayGo() {
            #expect(parse("Pay org fee due by friday").title == "Pay org fee")
            #expect(parse("Submit form this friday").title == "Submit form")
            #expect(parse("Essay - fri").title == "Essay")
            #expect(parse("Essay @ 3pm").title == "Essay")
        }

        @Test func testATimeWithoutAMOrPM() {
            #expect(parse("Essay fri 3:30").due == at(2026, 12, 18, 15, 30))
            #expect(parse("Essay 11:59").due == at(2026, 12, 13, 23, 59))
            #expect(parse("Essay fri 03:30").due == at(2026, 12, 18, 3, 30))
            #expect(parse("Essay fri 15:00").due == at(2026, 12, 18, 15))
            #expect(parse("Essay fri 9:30").due == at(2026, 12, 18, 9, 30))
        }

        @Test func testAWordInCapitalsIsntAlwaysAClass() {
            for courses in [["FDNACCT"], []] {
                let p = parse("MIDTERM FDNACCT fri 3pm", courses: courses)
                #expect(p.course == "FDNACCT")
                #expect(p.stationID == "exam")
                #expect(p.title == "MIDTERM")
            }
            #expect(parse("SUBMIT PAPERS FRIDAY").course == nil)
            #expect(parse("SUBMIT PAPERS FRIDAY").title == "SUBMIT PAPERS")
            #expect(parse("NSTP101 ESSAY FRIDAY", courses: []).course == "NSTP101", "a code with a number is one")
        }

        @Test func testTheNextDateOfSomethingThatRepeats() {
            let start = at(2026, 1, 31, 9)
            #expect(RepeatRule.weekly.next(after: at(2026, 12, 13), from: at(2026, 12, 4, 9), cal: cal) == at(2026, 12, 18, 9))
            #expect(RepeatRule.daily.next(after: at(2026, 12, 13, 9), from: at(2026, 1, 1, 9), cal: cal) == at(2026, 12, 14, 9))
            #expect(RepeatRule.monthly.next(after: at(2026, 2, 1), from: start, cal: cal) == at(2026, 2, 28, 9))
            #expect(RepeatRule.weekly.next(after: at(2026, 1, 1), from: start, cal: cal) == start, "it hasn't begun")
        }

        @Test func testADateInAnotherYearSaysWhich() {
            #expect(NewTask.when(ManualTask(due: at(2028, 1, 5, 15)), cal: cal, now: now).contains("2028"))
            #expect(!NewTask.when(ManualTask(due: at(2026, 12, 25, 15)), cal: cal, now: now).contains("2026"))
        }

        // MARK: The form that's filled in as you type

        /// What you picked by hand stays when you go on typing.
        @Test func testTheFormKeepsWhatYouPicked() throws {
            func read(_ s: String) throws -> ManualTask {
                try #require(NewTask.task(s, now: now, cal: cal, stations: StationDef.defaults, courses: []))
            }
            let blank = ManualTask.blank(cal: cal, now: now)
            let first = try read("Essay"), second = try read("Essay draft"), third = try read("Essay draft fri")
            var form = NewTaskSheet.filled(blank, from: first, before: blank)
            #expect(form.title == "Essay")
            form.due = at(2026, 12, 20, 9)
            form.note = "Two pages"
            form = NewTaskSheet.filled(form, from: second, before: first)
            #expect(form.title == "Essay draft")
            #expect(form.due == at(2026, 12, 20, 9))
            #expect(form.note == "Two pages")
            form = NewTaskSheet.filled(form, from: third, before: second)
            #expect(form.due == at(2026, 12, 18, 23, 59), "now the words say when")
            let none = try read("Essay draft, no due date")
            form = NewTaskSheet.filled(form, from: none, before: third)
            #expect(form.isUndated)
            #expect(form.title == "Essay draft")
            #expect(NewTaskSheet.filled(form, from: blank, before: none).title == "", "the line is empty again")
        }

        // MARK: An exam

        @Test func testAnExampleIsNoExam() {
            for yes in ["Final Exam", "exams", "Midterm examination", "Pre-exam review", "(exam)"] { #expect(Stations.saysExam(yes), "\(yes)") }
            for no in ["Example problems", "Examine the case", "Hexameter essay", "Worked examples", ""] { #expect(!Stations.saysExam(no), "\(no)") }
            #expect(Stations.says("exam", in: "chapter 3 examples") == false)
            #expect(Stations.says("long test", in: "long test 2"))
            #expect(!Stations.says("  ", in: "anything"))
            #expect(parse("Read examples fri").stationID != "exam")
            let feed = """
            BEGIN:VCALENDAR
            BEGIN:VEVENT
            UID:event-assignment-1
            SUMMARY:Worked examples
            DTSTART:20261218T120000Z
            END:VEVENT
            BEGIN:VEVENT
            UID:event-assignment-2
            SUMMARY:Final Exam
            DTSTART:20261219T120000Z
            END:VEVENT
            END:VCALENDAR
            """
            let found = CanvasFeed.entries(feed, tz: tz, from: at(2026, 12, 1), to: at(2027, 1, 1))
            #expect(found.map(\.kind) == ["Assignment", "Exam"])
        }

        // MARK: Calendar files

        @Test func testACancelledEventIsLeftOut() {
            let feed = """
            BEGIN:VCALENDAR
            BEGIN:VEVENT
            UID:1
            SUMMARY:Cancelled class
            DTSTART:20261218T120000Z
            STATUS:CANCELLED
            END:VEVENT
            BEGIN:VEVENT
            UID:2
            SUMMARY:Quiz
            DTSTART:20261219T120000Z
            STATUS:CONFIRMED
            END:VEVENT
            END:VCALENDAR
            """
            #expect(ICS.parse(feed, defaultTZ: tz).map(\.summary) == ["Quiz"])
        }

        /// The value begins after the colon that isn't in quotes, and "\\n" is a backslash and an n.
        @Test func testQuotesAndBackslashesInACalendar() {
            let feed = #"""
            BEGIN:VCALENDAR
            BEGIN:VEVENT
            UID:1
            SUMMARY;ALTREP="https://example.com/a:b":Room 5
            DESCRIPTION:Open C:\\new\, then read\nand rest
            DTSTART:20261218T120000Z
            END:VEVENT
            END:VCALENDAR
            """#
            let found = ICS.parse(feed, defaultTZ: tz).first
            #expect(found?.summary == "Room 5")
            #expect(found?.description == #"Open C:\new, then read"# + "\nand rest")
        }

        /// Half a calendar isn't all there is.
        @Test func testACalendarThatStoppedHalfway() {
            let whole = "BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nSUMMARY:Quiz\r\nDTSTART:20261218T120000Z\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n"
            #expect(throws: Never.self) { try ICS.calendar(whole) }
            #expect(throws: (any Error).self) { try ICS.calendar(String(whole.dropLast(20))) }
        }

        // MARK: Events that repeat

        /// The days in December 2026 and January 2027 that an event is on, as "Dec 14".
        func days(_ rule: String, start: String = "TZID=Asia/Manila:20261214T090000", more: String = "", from: Date? = nil) -> [String] {
            let feed = "BEGIN:VCALENDAR\nBEGIN:VEVENT\nUID:1\nSUMMARY:Class\nDTSTART;\(start)\nRRULE:\(rule)\n\(more)END:VEVENT\nEND:VCALENDAR"
            let fmt = Fmt(tz: tz)
            return SyncEngine.feedEntries(feed, source: .google, from: from ?? at(2026, 12, 1), to: at(2027, 1, 31), tz: tz).map { fmt.string($0.start, "MMM d") }
        }

        @Test func testAnEventIsOnEachOfItsDates() {
            #expect(days("FREQ=WEEKLY;UNTIL=20270105T155959Z") == ["Dec 14", "Dec 21", "Dec 28", "Jan 4"])
            #expect(days("FREQ=WEEKLY;BYDAY=MO,WE;COUNT=5") == ["Dec 14", "Dec 16", "Dec 21", "Dec 23", "Dec 28"])
            #expect(days("FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,FR;WKST=SU;UNTIL=20270115") == ["Dec 14", "Dec 18", "Dec 28", "Jan 1", "Jan 11", "Jan 15"])
            #expect(days("FREQ=DAILY;INTERVAL=3;COUNT=4") == ["Dec 14", "Dec 17", "Dec 20", "Dec 23"])
            #expect(days("FREQ=DAILY;COUNT=2", start: "VALUE=DATE:20261214") == ["Dec 14", "Dec 15"])
            #expect(days("FREQ=MONTHLY;BYDAY=3MO") == ["Dec 21", "Jan 18"])
            #expect(days("FREQ=MONTHLY;BYDAY=-1FR") == ["Dec 25", "Jan 29"])
            #expect(days("FREQ=MONTHLY;BYMONTHDAY=15,-1") == ["Dec 15", "Dec 31", "Jan 15"], "January 31 is past the end")
            #expect(days("FREQ=MONTHLY", start: "TZID=Asia/Manila:20261031T090000") == ["Dec 31"], "there's no November 31")
        }

        /// One that began years ago is only on the dates you look at.
        @Test func testAnEventFromLongAgo() {
            #expect(days("FREQ=WEEKLY", start: "TZID=Asia/Manila:20200106T090000", from: at(2027, 1, 10)) == ["Jan 11", "Jan 18", "Jan 25"])
            #expect(days("FREQ=YEARLY", start: "VALUE=DATE:20081225") == ["Dec 25"])
            #expect(days("FREQ=YEARLY", start: "VALUE=DATE:20040229").isEmpty)
            #expect(days("FREQ=WEEKLY;COUNT=3", start: "TZID=Asia/Manila:20200106T090000").isEmpty, "over long ago")
        }

        /// A rule that Listy doesn't know shows the first date, and nothing it isn't sure of.
        @Test func testARuleListyDoesntKnow() {
            #expect(days("FREQ=MONTHLY;BYDAY=MO,TU,WE,TH,FR;BYSETPOS=-1") == ["Dec 14"])
            #expect(days("FREQ=WEEKLY;COUNT=x") == ["Dec 14"])
            for bad in ["", "WEEKLY", "FREQ=HOURLY", "FREQ=WEEKLY;INTERVAL=0", "FREQ=WEEKLY;BYDAY=2MO", "FREQ=YEARLY;BYDAY=MO", "FREQ=DAILY;UNTIL=soon"] {
                #expect(ICSRule(bad, tz: tz) == nil, "\(bad)")
            }
        }

        // MARK: Calendars made to do harm (an invitation can come from anybody)

        /// Numbers no month has are a rule Listy doesn't know. (The smallest number there is has no opposite: Listy crashed on it.)
        @Test func testAnOddRuleCantCrashListy() {
            for bad in ["BYDAY=-9223372036854775808MO", "BYDAY=9223372036854775807FR", "BYDAY=6MO", "BYDAY=-6MO", "BYMONTHDAY=32",
                        "BYMONTHDAY=-9223372036854775808", "BYMONTHDAY=9223372036854775807",
                        "BYDAY=" + Array(repeating: "MO", count: 5_000).joined(separator: ","),
                        "BYMONTHDAY=" + Array(repeating: "1", count: 5_000).joined(separator: ",")] {
                #expect(ICSRule("FREQ=MONTHLY;" + bad, tz: tz) == nil, "\(bad.prefix(40))")
                #expect(days("FREQ=MONTHLY;" + bad) == ["Dec 14"], "\(bad.prefix(40))")
            }
            #expect(days("FREQ=MONTHLY;BYDAY=5TH") == ["Dec 31"])
            #expect(days("FREQ=MONTHLY;BYMONTHDAY=-31") == ["Jan 1"], "the 31st from the end; December's was before it began")
        }

        /// However many events have to be counted from long ago, there's an end to it. The others are still there.
        @Test func testACalendarCantKeepListyBusy() {
            func event(_ uid: Int, _ start: Date, _ rule: String?) -> ICSEvent {
                var e = ICSEvent()
                e.uid = "\(uid)"
                e.start = start
                e.rule = rule.flatMap { ICSRule($0, tz: tz) }
                return e
            }
            let from = at(2026, 12, 1), to = at(2027, 1, 31)
            let daily = event(1, at(2026, 12, 14, 9), "FREQ=DAILY")
            let three = ICS.between([daily, daily, daily], from: from, to: to, tz: tz, most: 60)
            #expect(three.count == 48 + 1 + 1, "all its dates, and then only the first of each")
            let old = event(2, at(1990, 1, 1, 9), "FREQ=DAILY;COUNT=1000000")
            let quiz = event(3, at(2026, 12, 18, 9), nil)
            let some = ICS.between([old, old, old, quiz, event(4, at(2026, 12, 14, 9), "FREQ=WEEKLY")], from: from, to: to, tz: tz, most: 3_000)
            #expect(some.map(\.uid) == ["3", "4"])
        }

        /// What repeats and lasts for years isn't on a thousand times at once. A term that comes back every year still is.
        @Test func testWhatLastsForYears() {
            func on(_ start: String, _ end: String, _ rule: String) -> [Date] {
                let feed = "BEGIN:VCALENDAR\nBEGIN:VEVENT\nUID:1\nSUMMARY:Term\nDTSTART;VALUE=DATE:\(start)\nDTEND;VALUE=DATE:\(end)\nRRULE:\(rule)\nEND:VEVENT\nEND:VCALENDAR"
                return SyncEngine.feedEntries(feed, source: .google, from: at(2026, 12, 1), to: at(2027, 1, 31), tz: tz).map(\.start)
            }
            let many = on("19900101", "20401231", "FREQ=DAILY").count
            #expect(many >= 60 && many < 130, "\(many)")
            #expect(on("20200803", "20201219", "FREQ=YEARLY") == [at(2026, 8, 3)])
        }

        /// Titles, instructions and addresses have an end, and so does a calendar.
        @Test func testNothingInACalendarIsEndless() {
            let long = String(repeating: "a", count: 100_000)
            let feed = "BEGIN:VCALENDAR\nBEGIN:VEVENT\nUID:1\nSUMMARY:\(long)\nDESCRIPTION:\(long)\nURL:https://dlsu.instructure.com/\(long)\nDTSTART:20261218T120000Z\nEND:VEVENT\nEND:VCALENDAR"
            let found = ICS.parse(feed, defaultTZ: tz).first
            #expect(found?.summary.count == ICS.longestTitle)
            #expect(found?.description?.count == ICS.longestWords)
            #expect(found?.url == nil)
            #expect(throws: Never.self) { try ICS.calendar(feed) }
            #expect(throws: (any Error).self) { try ICS.calendar(feed, most: 1_000) }
        }

        /// Words made to be slow to look through. (Each of these took minutes.)
        @Test func testLongWordsDontFreezeListy() {
            let began = Date()
            let n = 40_000
            #expect(Recordings.found(in: String(repeating: "[", count: n)).isEmpty)
            #expect(Recordings.found(in: "https://a.example/" + String(repeating: "!", count: n) + "a").isEmpty)
            #expect(Grouper.numbers(String(repeating: "a", count: n)).isEmpty)
            #expect(Grouper.numbers(String(repeating: "a", count: n) + " 4").count == 1)
            #expect(Date().timeIntervalSince(began) < 20)
            #expect(Recordings.found(in: "[Week 9 class] (https://dlsu.zoom.us/rec/share/abc)!?.").map(\.url.absoluteString) == ["https://dlsu.zoom.us/rec/share/abc"])
            #expect(Recordings.found(in: "Watch https://youtu.be/xyz...").map(\.url.absoluteString) == ["https://youtu.be/xyz"])
        }

        /// A class that's cancelled once, one that's moved, and one that's called off.
        @Test func testDatesThatChanged() {
            #expect(days("FREQ=WEEKLY;COUNT=4", more: "EXDATE;TZID=Asia/Manila:20261221T090000,20270104T090000\n") == ["Dec 14", "Dec 28"])
            let feed = """
            BEGIN:VCALENDAR
            BEGIN:VEVENT
            UID:1
            SUMMARY:Class
            DTSTART;TZID=Asia/Manila:20261214T090000
            DTEND;TZID=Asia/Manila:20261214T103000
            RRULE:FREQ=WEEKLY;COUNT=3
            END:VEVENT
            BEGIN:VEVENT
            UID:1
            SUMMARY:Class in another room
            DTSTART;TZID=Asia/Manila:20261222T130000
            RECURRENCE-ID;TZID=Asia/Manila:20261221T090000
            END:VEVENT
            BEGIN:VEVENT
            UID:1
            SUMMARY:Class
            STATUS:CANCELLED
            DTSTART;TZID=Asia/Manila:20261228T090000
            RECURRENCE-ID;TZID=Asia/Manila:20261228T090000
            END:VEVENT
            END:VCALENDAR
            """
            let found = SyncEngine.feedEntries(feed, source: .google, from: at(2026, 12, 1), to: at(2027, 1, 31), tz: tz)
            #expect(found.map(\.start) == [at(2026, 12, 14, 9), at(2026, 12, 22, 13)])
            #expect(found.map(\.title) == ["Class", "Class in another room"])
            #expect(found.first?.end == at(2026, 12, 14, 10, 30))
            #expect(Set(found.map(\.id)).count == 2)
        }

        /// Nine o'clock in New York is nine o'clock there all year, whatever time that is for you.
        @Test func testTheClocksChangeWhereItsHeld() throws {
            let feed = "BEGIN:VCALENDAR\nBEGIN:VEVENT\nUID:1\nSUMMARY:Call\nDTSTART;TZID=America/New_York:20270307T090000\nRRULE:FREQ=WEEKLY;COUNT=2\nEND:VEVENT\nEND:VCALENDAR"
            let found = SyncEngine.feedEntries(feed, source: .google, from: at(2027, 3, 1), to: at(2027, 3, 31), tz: tz)
            #expect(found.map(\.start) == [at(2027, 3, 7, 22), at(2027, 3, 14, 21)])
        }

        // MARK: Emails

        func mail(_ id: String, _ subject: String, _ text: String, sent: Date, html: Bool = false, from: String = "Prof <prof@example.com>") throws -> GmailMessage {
            let part: [String: Any] = ["mimeType": html ? "text/html" : "text/plain",
                                       "headers": [["name": "Subject", "value": subject], ["name": "From", "value": from]],
                                       "body": ["data": Data(text.utf8).base64EncodedString()]]
            let json: [String: Any] = ["id": id, "threadId": id, "internalDate": String(Int(sent.timeIntervalSince1970 * 1000)), "payload": part]
            return try JSONDecoder().decode(GmailMessage.self, from: JSONSerialization.data(withJSONObject: json))
        }

        @Test func testOnlyTheWordsOfAnEmailAreRead() throws {
            #expect(GmailParser.withoutCode("<p>Hi</p><STYLE type=x>.a{color:red}</style><p>there</p>") == "<p>Hi</p> <p>there</p>")
            #expect(GmailParser.withoutCode("a<!-- due jan 5 -->b") == "a b")
            #expect(GmailParser.withoutCode("a<script>never closed") == "a ")
            #expect(GmailParser.withoutCode("1 < 2 and <b>bold</b>") == "1 < 2 and <b>bold</b>")
            let long = "<style>" + String(repeating: ".x{margin:0}", count: 2_000) + "</style><p>The essay is due December 18, 2026 at 5:00 PM.</p>"
            let m = try mail("1", "Essay", long, sent: at(2026, 12, 10), html: true)
            guard case .dated(let e) = GmailParser.parse(m, account: nil, from: at(2026, 12, 1), to: at(2027, 1, 1), tz: tz) else {
                Issue.record("nothing was found in it")
                return
            }
            #expect(e.start == at(2026, 12, 18, 17))
            #expect(e.sent == at(2026, 12, 10))
        }

        /// "Graded" alone doesn't say that it's over.
        @Test func testAGradedRecitationIsSomethingToDo() {
            func skips(_ s: String) -> Bool { s.range(of: GmailParser.ignorePattern, options: [.regularExpression, .caseInsensitive]) != nil }
            #expect(!skips("Graded recitation on Friday"))
            for over in ["Assignment Graded: Essay", "Graded: Quiz 2", "Your essay has been graded", "Quiz 2 is now graded"] { #expect(skips(over), "\(over)") }
        }

        /// The last email about a task says when it's due now.
        @Test func testOnlyTheLastEmailAboutATaskCounts() {
            func e(_ id: String, _ due: Date, _ link: String?) -> SourceEntry {
                var e = SourceEntry(id: id, source: .gmail, title: "Essay", start: due)
                e.canvasURL = link.flatMap { URL(string: $0) }
                return e
            }
            let essay = "https://dlsu.instructure.com/courses/1/assignments/2", quiz = "https://dlsu.instructure.com/courses/1/quizzes/3"
            let found: [(sent: Date, entry: SourceEntry)] = [
                (at(2026, 12, 9), e("moved", at(2026, 12, 20), essay)), (at(2026, 12, 1), e("first", at(2026, 12, 15), essay)),
                (at(2026, 12, 2), e("quiz", at(2026, 12, 16), quiz)), (at(2026, 12, 3), e("other", at(2026, 12, 17), nil)),
                (at(2026, 12, 4), e("another", at(2026, 12, 18), nil))
            ]
            #expect(GmailParser.latest(found).map(\.id) == ["moved", "quiz", "other", "another"])
        }

        // MARK: What a server says

        @Test func testAWebPageIsNoErrorMessage() {
            #expect(HTTPError(status: 500, body: "\n<!DOCTYPE html><html>").localizedDescription == "Server returned 500.")
            #expect(HTTPError(status: 500, body: "Try later").localizedDescription == "Server returned 500. Try later")
        }

        /// Google refusing Listy isn't a class with nothing in it.
        @Test func testAClassIsntHiddenWhenListyIsRefused() {
            #expect(ClassroomClient.isHidden(HTTPError(status: 403, body: #"{"error": {"status": "PERMISSION_DENIED"}}"#)))
            for why in ["ACCESS_TOKEN_SCOPE_INSUFFICIENT", "rateLimitExceeded", "Quota exceeded", "SERVICE_DISABLED"] {
                #expect(!ClassroomClient.isHidden(HTTPError(status: 403, body: why)), "\(why)")
            }
        }
    }
}
