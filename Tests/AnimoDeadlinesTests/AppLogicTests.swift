import XCTest
@testable import AnimoDeadlines

/// Checks of the parts that read your sources, group duplicates, and work out dates and colors.
/// Nothing here touches the network, your Keychain or your saved tasks. Run with `swift test`.
final class AppLogicTests: XCTestCase {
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

    func testCourseCodeFromCanvas() {
        XCTAssertEqual(CourseCode.fromCanvas("[1261_FDNBUSM_C08B] - BUSINESS MATHEMATICS AND FINANCE"), "FDNBUSM")
        XCTAssertEqual(CourseCode.fromCanvas("1261_NSTP101_C08B"), "NSTP101")
        XCTAssertNil(CourseCode.fromCanvas("Business Mathematics"))
        XCTAssertNil(CourseCode.fromCanvas(nil))
    }

    func testCourseCodeGuess() {
        XCTAssertEqual(CourseCode.guess("FDNACCT C08B - Accounting"), "FDNACCT")
        XCTAssertNil(CourseCode.guess(""))
        XCTAssertEqual(CourseCode.guess("art club"), "art club")
    }

    // MARK: Grouping duplicates

    func testSameDeadlineFromTwoSourcesIsOneGroup() {
        let a = entry("canvas:1", .canvas, "Business Case Analysis", at(2026, 12, 18, 23, 59), course: "FDNBUSM")
        let b = entry("gmail:1", .gmail, "Business Case Analysis", at(2026, 12, 18, 23, 59), course: "FDNBUSM")
        let g = Grouper.group([b, a], cal: cal)
        XCTAssertEqual(g.count, 1)
        XCTAssertEqual(g[0].lead.source, .canvas, "Canvas leads the group")
        XCTAssertEqual(g[0].sources, [.canvas, .gmail])
    }

    func testDifferentCoursesStaySeparate() {
        let a = entry("canvas:1", .canvas, "Reflection paper", at(2026, 12, 18, 23, 59), course: "FDNECON")
        let b = entry("canvas:2", .canvas, "Reflection paper", at(2026, 12, 18, 23, 59), course: "NSTP101")
        XCTAssertEqual(Grouper.group([a, b], cal: cal).count, 2)
    }

    func testDifferentDaysStaySeparate() {
        let a = entry("canvas:1", .canvas, "Quiz 4", at(2026, 12, 18, 15), course: "FDNACCT", kind: "Quiz")
        let b = entry("canvas:2", .canvas, "Quiz 4", at(2026, 12, 19, 15), course: "FDNACCT", kind: "Quiz")
        XCTAssertEqual(Grouper.group([a, b], cal: cal).count, 2)
    }

    func testSameCanvasLinkGroupsEvenWithDifferentTitles() {
        var a = entry("canvas:1", .canvas, "Unit 4.7.7 Adjustments", at(2026, 12, 9, 13))
        var b = entry("gmail:9", .gmail, "Due date changed", at(2026, 12, 10, 13))
        a.canvasURL = URL(string: "https://dlsu.instructure.com/courses/1/assignments/2")
        b.canvasURL = a.canvasURL
        let g = Grouper.group([a, b], cal: cal)
        XCTAssertEqual(g.count, 1)
        XCTAssertNotNil(g[0].conflict, "different dates are flagged")
    }

    func testSimilarityIgnoresFillerWords() {
        XCTAssertEqual(Grouper.similarity("Reminder: the Reflection Paper", "Reflection paper"), 1.0)
        XCTAssertEqual(Grouper.similarity("", "Reflection"), 0)
    }

    func testGroupsAreSortedByStart() {
        let a = entry("1", .canvas, "Later", at(2026, 12, 20))
        let b = entry("2", .canvas, "Sooner", at(2026, 12, 15))
        XCTAssertEqual(Grouper.group([a, b], cal: cal).map(\.title), ["Sooner", "Later"])
    }

    // MARK: Tasks and dates

    func testEventsAreNotTasks() {
        XCTAssertFalse(DeadlineGroup(entries: [entry("1", .google, "Org meeting", now, kind: "Event")]).isTask)
        XCTAssertFalse(DeadlineGroup(entries: [entry("1", .google, "Rizal Day", now, kind: "Holiday")]).isTask)
        XCTAssertTrue(DeadlineGroup(entries: [entry("1", .canvas, "Essay", now)]).isTask)
    }

    func testAllDayTasksAreDueAtTheEndOfTheirDay() {
        var e = entry("1", .classroom, "Essay", at(2026, 12, 18))
        e.allDay = true
        XCTAssertEqual(day(DeadlineGroup(entries: [e]).due(cal: cal)), "2026-12-19 00:00")
    }

    func testTaskKeyPrefersTheCanvasLink() {
        var e = entry("gmail:5", .gmail, "Essay", now)
        e.canvasURL = URL(string: "https://dlsu.instructure.com/courses/1/assignments/2")
        XCTAssertEqual(DeadlineGroup(entries: [e]).taskKey, "url:https://dlsu.instructure.com/courses/1/assignments/2")
        XCTAssertEqual(DeadlineGroup(entries: [entry("gmail:6", .gmail, "x", now)]).taskKey, "gmail:6")
    }

    func testMultiDayEventsOccurOnEachDay() {
        var e = entry("1", .google, "Retreat", at(2026, 12, 14), kind: "Event")
        e.allDay = true
        e.end = at(2026, 12, 16)
        let g = DeadlineGroup(entries: [e])
        XCTAssertTrue(g.occurs(on: at(2026, 12, 14), cal: cal))
        XCTAssertTrue(g.occurs(on: at(2026, 12, 15), cal: cal))
        XCTAssertFalse(g.occurs(on: at(2026, 12, 16), cal: cal), "the end day is exclusive")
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

    func testICSParsing() {
        let evs = ICS.parse(feed, defaultTZ: tz)
        XCTAssertEqual(evs.count, 4)
        XCTAssertEqual(day(evs[0].start!), "2026-12-18 23:59", "UTC turned into Manila time")
        XCTAssertTrue(evs[1].allDay)
        XCTAssertEqual(evs[1].summary, "Final exam, room 401 [1261_FDNACCT_C08B]", "escaped comma")
        XCTAssertEqual(evs[1].description, "Bring a calculator\nand two pens")
        XCTAssertEqual(evs[2].summary, "Discussion: Data privacy [1261_NSTP101_C08B]", "folded line joined")
        XCTAssertEqual(day(evs[2].start!), "2026-12-16 09:00")
    }

    func testCanvasFeedEntries() {
        let e = CanvasClient.entries(fromFeed: feed, tz: tz, from: at(2026, 12, 1), to: at(2027, 1, 31))
        XCTAssertEqual(e.count, 3, "last year's item is outside the window")
        XCTAssertEqual(e[0].title, "Business Case Analysis")
        XCTAssertEqual(e[0].course, "FDNBUSM")
        XCTAssertEqual(e[0].kind, "Assignment")
        XCTAssertEqual(e[0].canvasURL?.absoluteString, "https://dlsu.instructure.com/courses/267912/assignments/2720805")
        XCTAssertEqual(e[1].kind, "Exam")
        XCTAssertEqual(e[2].kind, "Discussion")
    }

    func testCanvasNextPageLink() {
        let h = #"<https://x.instructure.com/api/v1/courses?page=1>; rel="current", <https://x.instructure.com/api/v1/courses?page=2>; rel="next""#
        XCTAssertEqual(CanvasClient.nextLink(h)?.absoluteString, "https://x.instructure.com/api/v1/courses?page=2")
        XCTAssertNil(CanvasClient.nextLink(#"<https://x/a>; rel="last""#))
    }

    // MARK: Gmail

    func testGmailTitleCleanup() {
        XCTAssertEqual(GmailParser.cleanTitle("Assignment Created - Business Case Analysis , [1261_FDNBUSM_C08B] - BUSINESS MATHEMATICS"), "Business Case Analysis")
        XCTAssertEqual(GmailParser.cleanTitle("Re: Fwd: Org fee"), "Org fee")
        XCTAssertEqual(GmailParser.cleanTitle("[DEADLINE] Last Day!!"), "[DEADLINE] Last Day!!")
    }

    func testGmailCanvasDueDates() {
        let sent = at(2026, 12, 5, 10)
        let a = GmailParser.canvasDue(in: "has changed to:\n\n  Dec 9 at 1pm\n\nClick here", sent: sent, tz: tz)
        XCTAssertEqual(day(a!.date), "2026-12-09 13:00")
        XCTAssertFalse(a!.allDay)
        let b = GmailParser.canvasDue(in: "due: Dec 10 at 11:59pm", sent: sent, tz: tz)
        XCTAssertEqual(day(b!.date), "2026-12-10 23:59")
        let c = GmailParser.canvasDue(in: "due: Jan 6", sent: sent, tz: tz)
        XCTAssertEqual(day(c!.date), "2027-01-06 00:00", "a January date in December means next year")
        XCTAssertTrue(c!.allDay)
        XCTAssertNil(GmailParser.canvasDue(in: "no dates here", sent: sent, tz: tz))
    }

    func testGmailKindsAndLinks() {
        XCTAssertEqual(GmailParser.kind(for: "FINAL EXAM schedule", fallback: "Deadline"), "Exam")
        XCTAssertEqual(GmailParser.kind(for: "Quiz Reminder: 4", fallback: "Deadline"), "Quiz")
        XCTAssertEqual(GmailParser.kind(for: "Org fee", fallback: "Deadline"), "Deadline")
        XCTAssertEqual(GmailParser.canvasLink(in: "Click: https://dlsu.instructure.com/courses/268067/assignments/2599306\n")?.absoluteString,
                       "https://dlsu.instructure.com/courses/268067/assignments/2599306")
        XCTAssertEqual(GmailParser.displayName("\"Registrar\" <registrar@dlsu.edu.ph>"), "Registrar")
    }

    // MARK: Classroom

    func testClassroomDueDates() {
        let timed = ClassroomClient.dueDate(ClassroomClient.DateParts(year: 2026, month: 12, day: 18), ClassroomClient.TimeParts(hours: 15, minutes: 59), tz: tz)
        XCTAssertEqual(day(timed!.date), "2026-12-18 23:59", "Classroom times are UTC")
        let allDay = ClassroomClient.dueDate(ClassroomClient.DateParts(year: 2026, month: 12, day: 18), nil, tz: tz)
        XCTAssertTrue(allDay!.allDay)
        XCTAssertEqual(day(allDay!.date), "2026-12-18 00:00")
        XCTAssertNil(ClassroomClient.dueDate(ClassroomClient.DateParts(year: nil, month: 12, day: 18), nil, tz: tz))
    }

    // MARK: Stations

    func testStationsCatchByTypeAndWords() {
        let list = StationDef.defaults
        let exam = DeadlineGroup(entries: [entry("1", .canvas, "Midterm review", now, kind: "Assignment")])
        XCTAssertEqual(Stations.station(for: exam, in: list).id, "exam", "the word midterm sends it to Exam")
        let quiz = DeadlineGroup(entries: [entry("2", .canvas, "Ratio analysis", now, kind: "Quiz")])
        XCTAssertEqual(Stations.station(for: quiz, in: list).id, "quiz")
        let other = DeadlineGroup(entries: [entry("3", .manual, "Buy groceries", now, kind: "Errand")])
        XCTAssertEqual(Stations.station(for: other, in: list).id, "other")
        XCTAssertTrue(Stations.isExam(exam, in: list))
        XCTAssertFalse(Stations.isExam(quiz, in: list))
    }

    func testStationListAlwaysEndsWithOneCatchAll() {
        var c = Config()
        c.stations = [StationDef(id: "x", name: "", color: 0xFFFFFF)]
        let list = Stations.list(c)
        XCTAssertEqual(list.count, 2)
        XCTAssertEqual(list[0].name, "Untitled")
        XCTAssertTrue(list.last!.catchAll)
    }

    func testColorMathRoundTrips() {
        for hex: UInt32 in [0xFFD9DF, 0xD6E9FF, 0x00703C, 0x3A4750, 0xF29F05] {
            let v = StationColor.hsl(hex)
            let back = StationColor.fromHSL(v.h, v.s, v.l)
            let (r1, g1, b1) = StationColor.rgb(hex)
            let (r2, g2, b2) = StationColor.rgb(back)
            XCTAssertLessThan(abs(r1 - r2) + abs(g1 - g2) + abs(b1 - b2), 0.03, String(format: "%06X", hex))
        }
        XCTAssertNotEqual(StationColor.ink(0xFBFAF5), 0xFBFAF5, "light paper gets a deeper ink")
    }

    // MARK: Small helpers

    func testRailSpanText() {
        XCTAssertEqual(Rail.span(hours: 0.2), "1H")
        XCTAssertEqual(Rail.span(hours: 5), "5H")
        XCTAssertEqual(Rail.span(hours: 29), "1D 5H")
        XCTAssertEqual(Rail.span(hours: 72), "3D")
        XCTAssertEqual(Rail.span(hours: -30), "1D 6H")
    }

    func testDurationText() {
        XCTAssertEqual(Report.duration(0), "0m")
        XCTAssertEqual(Report.duration(45), "45m")
        XCTAssertEqual(Report.duration(60), "1h")
        XCTAssertEqual(Report.duration(135), "2h 15m")
    }

    func testMetaLineSkipsMissingParts() {
        XCTAssertEqual(metaLine("FDNACCT", nil, "Due Dec 18"), "FDNACCT · Due Dec 18")
        XCTAssertEqual(metaLine(nil, ""), "")
    }

    func testOnlyHttpsLinksOpen() {
        XCTAssertNotNil(safeLink(URL(string: "https://dlsu.instructure.com")))
        XCTAssertNil(safeLink(URL(string: "http://example.com")))
        XCTAssertNil(safeLink(URL(string: "file:///etc/passwd")))
        XCTAssertNil(safeLink(nil))
    }

    func testPKCEMatchesTheStandardExample() {
        // RFC 7636, appendix B.
        XCTAssertEqual(PKCE.challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"), "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        XCTAssertGreaterThanOrEqual(PKCE.verifier().count, 43)
    }

    func testBase64URLRoundTrip() {
        let d = Data([0xfb, 0xff, 0x3e, 0x00, 0x10])
        XCTAssertFalse(d.base64URL.contains("+") || d.base64URL.contains("/") || d.base64URL.contains("="))
        XCTAssertEqual(Data(base64URL: d.base64URL), d)
    }

    func testFormEncoding() {
        XCTAssertEqual(FormEncoding.encode(["a": "x y&z"]), "a=x%20y%26z")
    }

    // MARK: Settings and reminders

    func testOldSettingsStillLoad() throws {
        let old = #"{"timeZoneID":"Asia/Manila","canvasEnabled":true}"#.data(using: .utf8)!
        let c = try JSONDecoder().decode(Config.self, from: old)
        XCTAssertTrue(c.canvasEnabled)
        XCTAssertEqual(c.cookMinutes, 50, "settings added later fall back to their defaults")
        XCTAssertEqual(c.stations.count, StationDef.defaults.count)
        let again = try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(c))
        XCTAssertEqual(again, c)
    }

    func testReminderOffsets() {
        XCTAssertEqual(ReminderLead.off.offsets, [])
        XCTAssertEqual(ReminderLead.both.offsets, [86_400, 3600])
    }

    func testOverviewWindows() {
        var c = Config()
        c.overviewRange = .week
        let w = Overview.window(c, cal: cal, now: now)
        XCTAssertEqual(w.duration, 7 * 86_400)
        XCTAssertTrue(w.contains(now))
        c.overviewRange = .term
        c.termStart = at(2026, 9, 1)
        c.termEnd = at(2026, 12, 19)
        let t = Overview.window(c, cal: cal, now: now)
        XCTAssertEqual(day(t.start), "2026-09-01 00:00")
        XCTAssertEqual(day(t.end), "2026-12-20 00:00", "the last day of term counts")
    }

    func testRepeatRulesStepCorrectly() {
        let start = at(2026, 12, 18, 23, 59)
        XCTAssertEqual(day(RepeatRule.daily.occurrence(3, from: start, cal: cal)!), "2026-12-21 23:59")
        XCTAssertEqual(day(RepeatRule.weekly.occurrence(2, from: start, cal: cal)!), "2027-01-01 23:59")
        XCTAssertEqual(day(RepeatRule.biweekly.occurrence(1, from: start, cal: cal)!), "2027-01-01 23:59")
    }

    func testQuickAddPieces() {
        XCTAssertEqual(QuickAdd.ordinal("18th"), 18)
        XCTAssertNil(QuickAdd.ordinal("181"))
        XCTAssertEqual(QuickAdd.timeOf("3:30pm", next: nil)?.minutes, 15 * 60 + 30)
        XCTAssertEqual(QuickAdd.timeOf("12am", next: nil)?.minutes, 0)
        XCTAssertEqual(QuickAdd.timeOf("9", next: "pm")?.words, 2)
        XCTAssertNil(QuickAdd.timeOf("pizza", next: nil))
        XCTAssertTrue(QuickAdd.isCourseLike("NSTP101"))
        XCTAssertTrue(QuickAdd.isCourseLike("FDNACCT"))
        XCTAssertFalse(QuickAdd.isCourseLike("LAB"))
        XCTAssertFalse(QuickAdd.isCourseLike("Essay"))
    }

    @MainActor
    func testTimerClock() {
        XCTAssertEqual(CookTimer.clock(50 * 60), "50:00")
        XCTAssertEqual(CookTimer.clock(3725), "1:02:05")
        XCTAssertEqual(CookTimer.clock(0), "00:00")
    }

    func testWidgetSnapshotRoundTrip() throws {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let s = WidgetSnapshot.sample
        let back = try dec.decode(WidgetSnapshot.self, from: enc.encode(s))
        XCTAssertEqual(back.upcoming.map(\.id), s.upcoming.map(\.id))
        XCTAssertEqual(back.total, 8)
    }
}
